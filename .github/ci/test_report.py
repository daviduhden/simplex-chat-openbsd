"""Regression cases for incomplete and inconsistent native results."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import report as report_module
from report import counts, validate, sandbox


class Reports(unittest.TestCase):
    def test_hspec(self):
        self.assertEqual(counts("chat", "432 examples, 0 failures\n432 examples, 2 failures, 3 pending\n"),
                         (432, 427, 2, 3, 0))
        self.assertEqual(counts("chat", "432 examples, 0 failures\r\n432 examples, 2 failures, 3 pending\r\n"),
                         (432, 427, 2, 3, 0))
        self.assertEqual(counts("mq", "432 examples, 0 failures\n"), (432, 0, 0, 0, 0))
        self.assertEqual(counts("mq", ""), (0, 0, 0, 0, 0))

    def test_custom(self):
        self.assertEqual(counts("openbsd", "OpenBSD cases: 3\nok   A\nFAIL B\nSKIP C\n"),
                         (3, 1, 1, 0, 1))
        self.assertEqual(counts("openbsd", "OpenBSD cases: 3\r\nok   A\r\nFAIL B\r\nSKIP C\r\n"),
                         (3, 1, 1, 0, 1))
        self.assertEqual(counts("lifecycle", "Native package lifecycle passed for x"), (1, 0, 1, 0, 0))
        self.assertEqual(counts("lifecycle",
                                "Native package lifecycle passed for x\nXFTP worker IPC checks passed\n"),
                         (1, 1, 0, 0, 0))
        self.assertEqual(counts("lifecycle",
                                "Native package lifecycle passed for x\nXFTP worker IPC checks passed\n"
                                "XFTP worker IPC checks passed\n"),
                         (1, 0, 1, 0, 0))

    def test_gate(self):
        identity = dict(suite="chat", commit="a" * 40, channel="stable", arch="amd64", run="7")
        result = dict(identity, executed=400, passed=400, discovered=400, seconds=4,
                      pending=0, failed=0, skipped=0, missing=0, exit=0,
                      kernel=f"OpenBSD {report_module.STABLE_RELEASE} GENERIC", sandbox=sandbox("chat"))
        validate(result, identity)
        for key in ("discovered", "executed", "passed", "pending", "failed", "skipped",
                    "missing", "exit", "commit", "arch", "run", "sandbox"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                validate(dict(result, **{key: 1}), identity)

    def test_stable_kernel_tracks_manifest(self):
        identity = dict(suite="chat", commit="a" * 40, channel="stable", arch="amd64", run="7")
        result = dict(identity, executed=400, passed=400, discovered=400, seconds=4,
                      pending=0, failed=0, skipped=0, missing=0, exit=0,
                      kernel=f"OpenBSD {report_module.STABLE_RELEASE}-stable GENERIC.MP",
                      sandbox=sandbox("chat"))
        validate(result, identity)
        with mock.patch.object(report_module, "STABLE_RELEASE", "99.99"):
            validate(dict(result, kernel="OpenBSD 99.99 (GENERIC.MP)"), identity)
            with self.assertRaises(ValueError):
                validate(result, identity)

    def test_openbsd_minimum_includes_ipc_tests(self):
        identity = dict(suite="openbsd", commit="a" * 40, channel="stable", arch="amd64", run="7")
        result = dict(identity, executed=81, passed=81, discovered=81, seconds=4,
                      pending=0, failed=0, skipped=0, missing=0, exit=0,
                      kernel=f"OpenBSD {report_module.STABLE_RELEASE} GENERIC", sandbox=sandbox("openbsd"))
        validate(result, identity)
        with self.assertRaises(ValueError):
            validate(dict(result, discovered=80, executed=80, passed=80), identity)

    def test_capture_survives_vm_sync(self):
        # vmactions copies the host work tree into the guest and back. A log
        # created under RUNNER_TEMP before the guest command runs would be
        # replaced by the empty copy pushed to the guest.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            openbsd = bin_dir / "openbsd"
            openbsd.write_text(
                "#!/bin/sh\n"
                "set -eu\n"
                "if [ -d \"$RUNNER_TEMP/reports\" ]; then\n"
                "  : > \"$RUNNER_TEMP/reports/native.log\"\n"
                "fi\n"
                f"printf 'OpenBSD {report_module.STABLE_RELEASE} (GENERIC.MP) #1: test\\n'\n"
                "printf 'XFTP worker IPC checks passed\\n'\n"
                "printf 'Native package lifecycle passed for simplex-openbsd-20261227p1-obsd80-stable-amd64-sqlite\\n'\n"
            )
            openbsd.chmod(0o755)
            out = root / "out"
            out.mkdir()
            package = "simplex-openbsd-20261227p1-obsd80-stable-amd64-sqlite.tgz"
            (out / package).write_bytes(b"package")
            runner_temp = root / "work" / "_temp"
            runner_temp.mkdir(parents=True)
            env = dict(
                os.environ,
                PATH=f"{bin_dir}:{os.environ['PATH']}",
                RUNNER_TEMP=str(runner_temp),
                ARCH="amd64",
                CHANNEL="stable",
                BACKEND="sqlite",
                SUITE="lifecycle",
                GITHUB_SHA="a" * 40,
                GITHUB_RUN_ID="1",
                GITHUB_STEP_SUMMARY=str(root / "summary"),
            )
            report = Path(__file__).resolve().parent / "report.py"
            result = subprocess.run(
                [sys.executable, "-B", str(report)],
                cwd=root,
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            log = (runner_temp / "reports" / "native.log").read_text()
            self.assertIn("Native package lifecycle passed", log)
            saved = json.loads((runner_temp / "reports" / "result.json").read_text())
            self.assertEqual(saved["passed"], 1)
            self.assertEqual(saved["package"], package)


if __name__ == "__main__":
    unittest.main()
