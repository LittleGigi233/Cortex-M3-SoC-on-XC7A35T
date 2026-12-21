#!/usr/bin/env python3
"""Merge a bootloader binary at ITCM 0 and an application at APP_BASE into the
word-per-line initialization file expected by the Cortex-M3 DesignStart IP."""

import argparse
from pathlib import Path


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--boot", required=True, type=Path)
    ap.add_argument("--app", required=True, type=Path)
    ap.add_argument("--app-base", type=lambda x: int(x, 0), default=0x4000)
    ap.add_argument("--itcm-size", type=lambda x: int(x, 0), default=0x10000)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--raw-out", type=Path)
    args = ap.parse_args()

    boot = args.boot.read_bytes()
    app = args.app.read_bytes()
    if not boot:
        raise SystemExit("bootloader binary is empty")
    if not app:
        raise SystemExit("application binary is empty")
    if len(boot) > args.app_base:
        raise SystemExit(
            f"bootloader is {len(boot)} bytes, exceeds APP_BASE {args.app_base:#x}"
        )
    if args.app_base + len(app) > args.itcm_size:
        raise SystemExit(
            f"application ends at {args.app_base + len(app):#x}, exceeds ITCM {args.itcm_size:#x}"
        )

    image = bytearray(args.itcm_size)
    image[: len(boot)] = boot
    image[args.app_base : args.app_base + len(app)] = app
    # Trim trailing complete zero words; the Cortex-M3 IP initializes the rest
    # of its BRAM to zero.
    last = len(image)
    while last >= 4 and image[last - 4 : last] == b"\0\0\0\0":
        last -= 4
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="ascii", newline="\n") as fh:
        for off in range(0, last, 4):
            word = int.from_bytes(image[off : off + 4], "little")
            fh.write(f"{word:08x}\n")
    if args.raw_out:
        args.raw_out.write_bytes(image[:last])
    print(
        f"boot: {len(boot)} bytes @0x00000000; app: {len(app)} bytes "
        f"@{args.app_base:#010x}; image words: {last // 4}; file: {args.out}"
    )


if __name__ == "__main__":
    main()
