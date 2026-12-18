"""Generate a lazy forwarding table and an ELF export list for one SDK library."""

import os
import re
import subprocess
import sys
from pathlib import Path

SPECIAL = {
    "hipGetErrorName", "hipGetErrorString", "hipApiName", "hiprtcGetErrorString", "hiprtcVersion",
    "hipblasStatusToString", "rocblas_status_to_string", "miopenGetErrorString",
    "hipsparseGetErrorName", "hipsparseGetErrorString", "rocsparse_get_status_name",
    "rocsparse_get_status_description", "rocsparse_error_get_message", "hipGetCmdName",
    "hipKernelNameRef", "hipKernelNameRefByPtr", "__hipGetPCH",
}


def fallback(symbol):
    if symbol in ("hipGetDeviceCount", "hipDriverGetVersion", "hipRuntimeGetVersion"):
        return "missing_hip_int"
    if symbol.startswith(("__hipRegister", "__hipUnregister")):
        return ".Lskip_registration"
    if symbol in SPECIAL:
        return "shim_fallback_" + symbol
    return ".Lstatus"


def exports(library):
    lines = subprocess.check_output(
        ["nm", "-D", "--defined-only", library], env=dict(os.environ, LC_ALL="C"), text=True
    )
    names = set()
    for line in lines.splitlines():
        fields = line.split()
        if len(fields) != 3 or fields[1] not in ("T", "W"):
            continue
        symbol = fields[2].split("@")[0]
        if re.fullmatch(r"(?:__hip|hip|roc|miopen)[a-zA-Z0-9_]+", symbol):
            names.add(symbol)
    if not names:
        sys.exit("no ROCm C exports in " + library)
    return sorted(names)


def main():
    _, library, error, output = sys.argv
    soname = Path(library).name
    if not re.fullmatch(r"lib[a-zA-Z0-9_.+-]+\.so\.[0-9]+", soname):
        sys.exit("invalid SONAME: " + soname)
    names = exports(library)
    template = Path(__file__).with_name("dispatch.S").read_text()
    with open(output + ".S", "w") as asm:
        asm.write(template)
        asm.write(f"""
.section .rodata
.globl backend_soname
.hidden backend_soname
backend_soname:
    .asciz "{soname}"
.text
.Lstatus:
    mov ${int(error)}, %eax
    ret
""")
        for symbol in names:
            asm.write(f"export_api {symbol}, {fallback(symbol)}\n")
    symbols = "".join(f"  {name};\n" for name in names)
    if soname.startswith("libhipblaslt.so."):
        # Export the typed C++ wrappers using the compiler's own ABI.
        symbols += "  _ZN13hipblaslt_ext*;\n"
    Path(output + ".lds").write_text("{ global:\n" + symbols + "local: *;\n};\n")


if __name__ == "__main__":
    main()
