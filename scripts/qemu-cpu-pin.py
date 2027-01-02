#!/usr/bin/env python3
"""Run QEMU with each vCPU thread pinned to one fixed runner CPU.

GitHub-hosted Ubuntu 24.04 runners on AWS use nested KVM on Intel Xeon
6975P-C hosts.  Moving a vCPU thread between runner CPUs can make VM entry
fail with KVM_EXIT_FAIL_ENTRY (hardware error 0x7), leaving the guest
unresponsive while QEMU stays alive.  Pin each vCPU thread to its own fixed
CPU.  Keep QEMU and the other helper threads off vCPU migration until the
vCPU threads are pinned, then let non-vCPU threads use all allowed CPUs so
I/O and the main loop are not confined to a single CPU.
"""

import ctypes
import os
import re
import signal
import subprocess
import sys
import time

PR_SET_PDEATHSIG = 1
VCPU_THREAD = re.compile(r"^CPU\s+(\d+)/")
SMP_VALUE = re.compile(r"^(?:(\d+)|.*(?:^|,)cpus=(\d+)(?:,|$))")


def expected_vcpus(args: list[str]) -> int:
    for index, arg in enumerate(args):
        if arg == "-smp" and index + 1 < len(args):
            match = SMP_VALUE.match(args[index + 1])
            if match:
                value = match.group(1) or match.group(2)
                try:
                    return max(1, int(value))
                except ValueError:
                    pass
    return 1


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: qemu-cpu-pin.py QEMU [ARGS...]", file=sys.stderr)
        return 2

    target = sys.argv[1]
    args = sys.argv[2:]
    try:
        cpus = sorted(os.sched_getaffinity(0))
    except (AttributeError, OSError):
        cpus = list(range(os.cpu_count() or 1))
    if not cpus:
        cpus = [0]
    wanted = expected_vcpus(args)

    def pin(pid: int, cpu_set: set[int]) -> None:
        try:
            os.sched_setaffinity(pid, cpu_set)
        except (AttributeError, OSError):
            pass

    def child_setup() -> None:
        try:
            libc = ctypes.CDLL(None, use_errno=True)
            libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
        except Exception:
            pass
        # Keep the child on one CPU while its vCPU threads are being pinned.
        pin(0, {cpus[0]})

    try:
        proc = subprocess.Popen(
            [target] + args,
            preexec_fn=child_setup,
        )
    except OSError as exc:
        print(f"qemu-cpu-pin: cannot run {target}: {exc}", file=sys.stderr)
        return 127

    def forward(signum: int, _frame) -> None:
        try:
            proc.send_signal(signum)
        except ProcessLookupError:
            pass

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, forward)

    vcpu_tids: dict[int, int] = {}
    released = False
    deadline = time.monotonic() + 2.0

    def sweep() -> None:
        nonlocal released
        task_dir = f"/proc/{proc.pid}/task"
        try:
            tids = os.listdir(task_dir)
        except OSError:
            return
        for entry in tids:
            try:
                tid = int(entry)
            except ValueError:
                continue
            if tid in vcpu_tids:
                continue
            try:
                with open(f"{task_dir}/{entry}/comm", encoding="ascii") as comm_file:
                    comm = comm_file.read().strip()
            except OSError:
                continue
            match = VCPU_THREAD.match(comm)
            if match:
                index = int(match.group(1))
                pin(tid, {cpus[index % len(cpus)]})
                vcpu_tids[tid] = index
        if not released and (
            len(vcpu_tids) >= wanted or time.monotonic() >= deadline
        ):
            for entry in tids:
                try:
                    tid = int(entry)
                except ValueError:
                    continue
                if tid not in vcpu_tids:
                    pin(tid, set(cpus))
            released = True

    while True:
        sweep()
        rc = proc.poll()
        if rc is not None:
            break
        time.sleep(0.02)
    return rc if rc >= 0 else 128 - rc


if __name__ == "__main__":
    sys.exit(main())
