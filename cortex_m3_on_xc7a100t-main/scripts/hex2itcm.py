#!/usr/bin/env python3
"""Convert a Keil Intel HEX file into the word-per-line ITCM init file
expected by the ARM Cortex-M3 DesignStart IP (ITCM_INIT_FILE)."""

import argparse
import sys


def parse_intel_hex(path, base, size):
    mem = bytearray(size)
    seen = bytearray(size)
    upper = base & 0xFFFF0000

    with open(path, "r", encoding="ascii") as fh:
        for lineno, raw in enumerate(fh, 1):
            line = raw.strip()
            if not line:
                continue
            if not line.startswith(":"):
                raise ValueError("line %d: not an Intel HEX record" % lineno)
            try:
                rec = bytes.fromhex(line[1:])
            except ValueError as exc:
                raise ValueError("line %d: %s" % (lineno, exc))
            if len(rec) < 5 or (sum(rec) & 0xFF) != 0:
                raise ValueError("line %d: checksum/length error" % lineno)

            count = rec[0]
            addr = (rec[1] << 8) | rec[2]
            rtype = rec[3]
            data = rec[4:-1]
            if count != len(data):
                raise ValueError("line %d: byte count mismatch" % lineno)

            if rtype == 0x00:
                absolute = upper + addr
                offset = absolute - base
                if offset < 0 or offset + len(data) > size:
                    raise ValueError(
                        "line %d: address 0x%08X outside configured range" % (lineno, absolute)
                    )
                mem[offset:offset + len(data)] = data
                seen[offset:offset + len(data)] = b"\x01" * len(data)
            elif rtype == 0x04:
                upper = (data[0] << 24) | (data[1] << 16)
            elif rtype in (0x03, 0x05):
                # Start address records do not describe memory contents.
                pass
            elif rtype == 0x01:
                break
            else:
                raise ValueError("line %d: unsupported record type 0x%02X" % (lineno, rtype))

    return mem, seen


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("input_hex", help="Keil Intel HEX input")
    ap.add_argument("output_hex", help="ITCM_INIT_FILE output")
    ap.add_argument("--base", type=lambda x: int(x, 0), default=0, help="memory base (default 0)")
    ap.add_argument("--size", type=lambda x: int(x, 0), default=0x10000, help="memory size (default 64 KB)")
    args = ap.parse_args()

    try:
        mem, seen = parse_intel_hex(args.input_hex, args.base, args.size)
    except (OSError, ValueError) as exc:
        print("error: %s" % exc, file=sys.stderr)
        return 1

    used = [i for i, flag in enumerate(seen) if flag]
    if not used:
        print("error: no data records found", file=sys.stderr)
        return 1

    last = max(used)
    word_count = (last + 4) // 4

    with open(args.output_hex, "w", encoding="ascii", newline="\n") as fh:
        for idx in range(word_count):
            off = idx * 4
            word = (mem[off] | (mem[off + 1] << 8) |
                    (mem[off + 2] << 16) | (mem[off + 3] << 24))
            fh.write("%08x\n" % word)

    print("wrote %d words to %s" % (word_count, args.output_hex))
    print("base 0x%08X, last used byte 0x%08X" % (args.base, args.base + last))
    return 0


if __name__ == "__main__":
    sys.exit(main())
