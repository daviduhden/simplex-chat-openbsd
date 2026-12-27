"""Record native suite output and validate the full matrix before promotion."""
import hashlib
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

env = os.environ
minimum = {"chat": 100, "mq": 100, "openbsd": 50, "lifecycle": 1}


def counts(suite, log):
    if suite == "openbsd":
        found = re.findall(r"^OpenBSD cases: (\d+)$", log, re.M)
        passed, failed, skipped = (len(re.findall("^" + word + " +", log, re.M))
                                   for word in ("ok", "FAIL", "SKIP"))
        return (int(found[0]) if len(found) == 1 else 0, passed, failed, 0, skipped)
    if suite == "lifecycle":
        passed = int(log.count("Native package lifecycle passed for ") == 1
                     and "XFTP worker IPC checks passed" in log)
        return 1, passed, 1 - passed, 0, 0
    results = re.findall(r"^(\d+) examples?, (\d+) failures?(?:, (\d+) pending)?\s*$", log, re.M)
    if len(results) != 2 or int(results[0][1]):
        return (int(results[0][0]) if results else 0, 0, 0, 0, 0)
    total, failed, pending = (int(x or 0) for x in results[1])
    return int(results[0][0]), total - failed - pending, failed, pending, 0


def identity(arch, channel, backend, suite):
    return dict(arch=arch, channel=channel, backend=backend, suite=suite,
                commit=env["GITHUB_SHA"], run=env["GITHUB_RUN_ID"],
                platform="QEMU emulation" if arch == "arm64" else "OpenBSD VM")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def validate(r, expected):
    require(all(r[k] == v for k, v in expected.items()), "Report identity mismatch")
    n = r["discovered"]
    require(n >= minimum[r["suite"]] and n == r["executed"] == r["passed"]
            and r["failed"] == r["skipped"] == r["pending"] == r["missing"] == r["exit"] == 0
            and r["seconds"] > 0 and re.match(r"^OpenBSD (?:8\.0(?:-stable)? |[0-9]+\.[0-9]+-current )", r["kernel"])
            and (r["channel"] == "current") == ("-current" in r["kernel"])
            and r["sandbox"] == sandbox(r["suite"]), f"Incomplete suite: {r}")


def sandbox(suite):
    return {"lifecycle": "service policies and worker IPC", "openbsd": "kernel probes"}.get(
        suite, "isolated loopback domain")


def record():
    arch, channel, backend, suite = (env[k] for k in ("ARCH", "CHANNEL", "BACKEND", "SUITE"))
    expected = identity(arch, channel, backend, suite)
    command = ("sh scripts/test-packages.sh \"$PWD\"/out/*.tgz" if suite == "lifecycle"
               else f"/bin/ksh scripts/test-upstream.ksh {channel} {arch} {backend} {suite}")
    script = Path(env["RUNNER_TEMP"]) / "run-native"
    script.write_text('set -eu\n[ "$(machine)" = ' + arch + ' ]\nsysctl -n kern.version\nexec ' + command + '\n')
    if suite == "lifecycle":
        package, = Path("out").glob("*.tgz")
        expected["package"] = package.name
        expected["sha256"] = hashlib.sha256(package.read_bytes()).hexdigest()
    start = time.monotonic()
    path = Path(env["RUNNER_TEMP"]) / "reports"
    path.mkdir()
    with (path / "native.log").open("wb") as file:
        with subprocess.Popen(["openbsd", str(script)], stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as proc:
            for line in proc.stdout:
                file.write(line)
                sys.stdout.buffer.write(line)
    log = (path / "native.log").read_text(errors="replace")
    found, passed, failed, pending, skipped = counts(suite, log)
    kernel = re.search(r"^OpenBSD [^\n]+", log, re.M)
    r = dict(expected, discovered=found, executed=passed + failed, passed=passed, failed=failed,
             pending=pending, skipped=skipped, missing=max(0, found-passed-failed-pending-skipped),
             seconds=round(time.monotonic()-start, 3), exit=proc.returncode,
             kernel=kernel[0] if kernel else "", sandbox=sandbox(suite) if not proc.returncode else "unverified")
    (path / "result.json").write_text(json.dumps(r, indent=2))
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print("~~~json", json.dumps(r, indent=2), "~~~", sep="\n", file=summary)
    # One JUnit integration case per invocation. Individual counts live in JSON.
    root = ET.Element("testsuite", name=suite, tests="1", time=str(r["seconds"]))
    case = ET.SubElement(root, "testcase", name=f"{arch}-{channel}-{backend}-{suite}")
    try:
        validate(r, expected)
    except ValueError as exc:
        root.set("failures", "1")
        ET.SubElement(case, "failure").text = str(exc)
        raise
    finally:
        ET.ElementTree(root).write(path / "junit.xml", encoding="utf-8")


def aggregate(arch):
    rows = []
    for channel, backend, suite in itertools.product(("stable", "current"),
                                                     ("sqlite", "postgresql"), minimum):
        directory = Path("reports") / f"report-{arch}-{channel}-{backend}-{suite}"
        r = json.loads((directory / "result.json").read_text())
        validate(r, identity(arch, channel, backend, suite))
        require(counts(suite, (directory / "native.log").read_text(errors="replace"))
                == (r["passed"], r["passed"], 0, 0, 0), "Report and log differ")
        xml = ET.parse(directory / "junit.xml").getroot()
        require(xml.tag == "testsuite" and xml.get("name") == suite and xml.get("tests") == "1"
                and len(xml) == 1 and xml[0].tag == "testcase" and len(xml[0]) == 0
                and xml[0].get("name") == f"{arch}-{channel}-{backend}-{suite}", "Invalid JUnit")
        if suite == "lifecycle":
            require(re.fullmatch(r"[a-f0-9]{64}", r["sha256"]) and
                    r["package"].endswith(f"-{channel}-{arch}-{backend}.tgz"), "Missing package identity")
        rows.append(r)
    for backend, suite in itertools.product(("sqlite", "postgresql"), minimum):
        require(len({r["passed"] for r in rows if r["backend"] == backend and r["suite"] == suite}) == 1,
                "Channel coverage mismatch")
    Path(f"validation-{arch}.json").write_text(json.dumps(rows, indent=2))
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"Verified {len(rows)} suite reports on {arch}, {sum(r['passed'] for r in rows)} cases.", file=summary)


if __name__ == "__main__":
    if len(sys.argv) == 1:
        record()
    else:
        aggregate(sys.argv[1])
