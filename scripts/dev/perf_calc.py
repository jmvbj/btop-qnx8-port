#!/usr/bin/env python3
"""Compute the overhead from two perfsnap snapshots. Input lines: PERF_A key=val ... and PERF_B key=val ...
Prints "btop% procnto% busy%" (all in % of one CPU), or "ERR ERR ERR" if data is missing."""
import sys


def parse(line: str) -> dict:
    return {k: int(v) for k, v in (kv.split("=", 1) for kv in line.split()[1:] if "=" in kv)}


def main() -> int:
    snaps = {}
    with open(sys.argv[1], encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith(("PERF_A", "PERF_B")):
                snaps[line.split()[0]] = parse(line)
    a, b = snaps.get("PERF_A", {}), snaps.get("PERF_B", {})
    keys = ("mono_ns", "proc_ns", "procnto_work_ns", "idle_ns")
    if not all(k in a and k in b for k in keys):
        print("ERR ERR ERR")
        return 1
    wall = b["mono_ns"] - a["mono_ns"]
    # system busy = number of CPUs x wall time - idle time; the caller passes the CPU count
    ncpu = int(sys.argv[2]) if len(sys.argv) > 2 else 4
    btop = 100.0 * (b["proc_ns"] - a["proc_ns"]) / wall
    work = 100.0 * (b["procnto_work_ns"] - a["procnto_work_ns"]) / wall
    busy = 100.0 * (ncpu * wall - (b["idle_ns"] - a["idle_ns"])) / wall
    print(f"{btop:.2f} {work:.2f} {busy:.1f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
