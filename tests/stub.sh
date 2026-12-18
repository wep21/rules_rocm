#!/usr/bin/env bash
# Exercise the x86_64 forwarding ABI without a GPU or ROCm installation.
set -euo pipefail
cd "$(dirname "$0")/.."
cc=${CC:-cc}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/sdk/lib" "$work/empty"

soname=librules_rocm_test_hip.so.42
real="$work/sdk/lib/$soname"
"$cc" -shared -fPIC -Wl,-soname,"$soname" -x c - -o "$real" <<'C'
int hipGetDeviceCount(int* n) { *n = 3; return 0; }
__attribute__((weak)) int hipRuntimeGetVersion(int* n) { *n = 717; return 0; }
const char* hipblasStatusToString(int status) { return status == 7 ? "real" : "wrong"; }
// The seventh integer and ninth double arrive on the stack under the SysV ABI.
int hipMixed(int a, int b, int c, int d, int e, int f, int g,
             double h, double i, double j, double k, double l,
             double m, double n, double o, double p) {
    return a == 1 && b == 2 && c == 3 && d == 4 && e == 5 && f == 6 &&
           h == 0.5 && i == 1.5 && j == 2.5 && k == 3.5 && l == 4.5 &&
           m == 5.5 && n == 6.5 && o == 7.5 && p == 8.5 ? g : -1;
}
int hipData = 1;
int unrelated(void) { return 0; }
C

python3 rocm/private/generate.py "$real" 100 "$work/shim"
"$cc" -shared -fPIC "$work/shim.S" rocm/private/loader.c rocm/private/status_fallbacks.c \
    -Wl,--version-script="$work/shim.lds" -ldl -lpthread -o "$work/libstub.so"
nm -D --defined-only -j "$work/libstub.so" | LC_ALL=C sort > "$work/exports"
diff -u - "$work/exports" <<'EXPECTED'
hipGetDeviceCount
hipMixed
hipRuntimeGetVersion
hipblasStatusToString
EXPECTED

"$cc" -DSONAME="\"$soname\"" -x c - -L"$work" -lstub -ldl "-Wl,-rpath,\$ORIGIN" -o "$work/client" <<'C'
#define _GNU_SOURCE
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
int hipGetDeviceCount(int*);
int hipRuntimeGetVersion(int*);
const char* hipblasStatusToString(int);
int hipMixed(int, int, int, int, int, int, int,
             double, double, double, double, double, double, double, double, double);

int main(int argc, char** argv) {
    assert(argc == 2);
    const int missing = strcmp(argv[1], "missing") == 0;
    assert(!dlopen(SONAME, RTLD_NOLOAD | RTLD_NOW));
    for (int call = 0; call < 2; ++call) {
        assert(hipMixed(1, 2, 3, 4, 5, 6, 7 + call, 0.5, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5)
               == (missing ? 100 : 7 + call));
        void* handle = dlopen(SONAME, RTLD_NOLOAD | RTLD_NOW);
        assert((handle == NULL) == missing);
        if (handle) dlclose(handle);
        int count = -1, version = -1;
        assert(hipGetDeviceCount(&count) == (missing ? 100 : 0));
        assert(count == (missing ? 0 : 3));
        assert(hipRuntimeGetVersion(&version) == (missing ? 100 : 0));
        assert(version == (missing ? 0 : 717));
        assert(!strcmp(hipblasStatusToString(7), missing ? "ROCm library unavailable" : "real"));
    }
    printf("PASS stub %s\n", argv[1]);
}
C

deps=$(readelf -d "$work/client")
[[ $deps == *'[libstub.so]'* && $deps != *"[$soname]"* ]]
unset HIP_PATH LD_LIBRARY_PATH
ROCM_PATH="$work/empty" "$work/client" missing
ROCM_PATH="$work/sdk" "$work/client" present
