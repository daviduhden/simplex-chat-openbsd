#!/usr/bin/env python3
"""Run QEMU with each vCPU thread pinned to one fixed runner CPU.

GitHub-hosted Ubuntu 24.04 runners on AWS use nested KVM on Intel Xeon
6975P-C hosts.  Moving a vCPU thread between runner CPUs can make VM entry
fail with KVM_EXIT_FAIL_ENTRY (hardware error 0x7), leaving the guest
unresponsive while QEMU stays alive.  Keep every vCPU thread on its own
fixed CPU and keep the remaining QEMU threads on the last allowed CPU.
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

    def pin(pid: int, cpu: int) -> None:
        try:
            os.sched_setaffinity(pid, {cpu})
        except (AttributeError, OSError):
            pass

    def child_setup() -> None:
        try:
            libc = ctypes.CDLL(None, use_errno=True)
            libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
        except Exception:
            pass
        pin(0, cpus[0])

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

    pinned: dict[int, int] = {}
    vcpu_cpu = {}
    non_vcpu_cpu = cpus[-1] if len(cpus) > 1 else cpus[0]

    def sweep() -> None:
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
            if tid in pinned:
                continue
            try:
                with open(f"{task_dir}/{entry}/comm", encoding="ascii") as comm_file:
                    comm = comm_file.read().strip()
            except OSError:
                continue
            match = VCPU_THREAD.match(comm)
            if match:
                index = int(match.group(1))
                if index not in vcpu_cpu:
                    vcpu_cpu[index] = cpus[index % len(cpus)]
                cpu = vcpu_cpu[index]
            else:
                cpu = non_vcpu_cpu
            pin(tid, cpu)
            pinned[tid] = cpu

    while True:
        sweep()
        rc = proc.poll()
        if rc is not None:
            break
        time.sleep(0.02)
    return rc if rc >= 0 else 128 - rc


if __name__ == "__main__":
    sys.exit(main())
