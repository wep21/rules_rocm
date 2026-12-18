#!/usr/bin/env python3
"""Generate a candidate manifest from a reviewed AMD APT Packages.gz index."""
import argparse
import gzip
import json
from pathlib import Path
import re


def release(index, version):
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError(version)
    minor = version.rsplit(".", 1)[0]
    groups = ("base","llvm","runtime","runtime-dev","sysdeps","blas-dev","blas-host","hipblas-common-dev","solver-dev","solver-host","profiler-base","math-common","sparse-dev","sparse-host","fft-dev","fft-host","dnn-dev","dnn-host","ccl-dev","rand-dev","amdsmi")
    wanted = {f"amdrocm-{name}{minor}" for name in groups}
    packages = {}
    for paragraph in index.split("\n\n"):
        fields = dict(line.split(": ", 1) for line in paragraph.splitlines()
                      if not line.startswith(" ") and ": " in line)
        name = fields.get("Package")
        if name not in wanted or fields.get("Architecture") != "amd64":
            continue
        if fields["Version"].split("-", 1)[0] != version:
            continue
        digest = fields["SHA256"]
        path = fields["Filename"]
        if (name in packages or not re.fullmatch("[0-9a-f]{64}", digest)
                or not re.fullmatch(r"pool/main/[a-zA-Z0-9_.+~-]+\.deb", path)):
            raise ValueError(f"unexpected or duplicate package {name}")
        packages[name] = dict(filename=path, sha256=digest, size=int(fields["Size"]))
    if wanted != packages.keys():
        raise ValueError(f"missing packages: {wanted - packages.keys()}")
    return dict(base_url="https://stable.repo.amd.com/rocm/core/packages/ubuntu2404/",
                prefix=f"opt/rocm/core-{minor}", packages=dict(sorted(packages.items())))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path)
    parser.add_argument("versions", nargs="+")
    args = parser.parse_args()
    with gzip.open(args.index, "rt") as stream:
        data = stream.read()
    print(json.dumps({v: release(data, v) for v in args.versions}, indent=2))
