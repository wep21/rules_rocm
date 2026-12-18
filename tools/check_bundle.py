#!/usr/bin/env python3
"""Check one HIP kernel TU's uncompressed Clang bundle in a Linux ELF64 file."""
import argparse
from pathlib import Path
import struct


def section(data, name):
    if data[:6] != b"\x7fELF\x02\x01":
        raise ValueError("expected little-endian ELF64")
    shoff, = struct.unpack_from("<Q", data, 40)
    stride, count, strings = struct.unpack_from("<HHH", data, 58)
    if stride < 64 or strings >= count or shoff + stride * count > len(data):
        raise ValueError("bad ELF section table")

    def entry(index):
        start = shoff + stride * index
        offset, size = struct.unpack_from("<QQ", data, start + 24)
        return data[offset:offset + size]

    names = entry(strings)
    for i in range(count):
        pos, = struct.unpack_from("<I", data, shoff + stride * i)
        if names[pos:].split(b"\0", 1)[0] == name:
            return entry(i)
    raise ValueError(f"missing {name!r}")


def get_archs(data):
    fat = section(data, b".hip_fatbin")
    magic = b"__CLANG_OFFLOAD_BUNDLE__"
    if not fat.startswith(magic):
        raise ValueError("expected uncompressed HIP bundle")
    count, = struct.unpack_from("<Q", fat, len(magic))
    cursor = len(magic) + 8
    archs = []
    for _ in range(count):
        offset, size, length = struct.unpack_from("<QQQ", fat, cursor)
        cursor += 24
        target = fat[cursor:cursor + length].decode("ascii")
        cursor += length
        if "amdgcn-amd-amdhsa--" not in target:
            continue
        code = fat[offset:offset + size]
        if (len(code) != size or len(code) < 64 or code[:6] != b"\x7fELF\x02\x01"
                or struct.unpack_from("<H", code, 18)[0] != 224):  # EM_AMDGPU
            raise ValueError(f"invalid GPU code object for {target}")
        archs.append(target.split("--", 1)[1])
    return sorted(archs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path)
    parser.add_argument("archs", help="expected targets, comma-separated")
    args = parser.parse_args()
    actual = get_archs(args.elf.read_bytes())
    expected = sorted(args.archs.split(","))
    if actual != expected:
        raise SystemExit(f"expected {expected}, got {actual}")
    print(f"PASS {args.elf} contains AMDGPU ELF code for {', '.join(actual)}")


if __name__ == "__main__":
    main()
