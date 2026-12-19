# Testing rules_rocm

Run the checks from the repository root on Linux x86_64 with Bazel, a C++ toolchain, Bash, Python 3, binutils and `ldd`.

Select `hermetic`, `system` or `both` in scripts that accept an SDK argument. Set `ROCM_PATH` to the installed SDK root for system builds and for loading real libraries through stubs.

## Continuous integration

[GitHub Actions](https://github.com/wep21/rules_rocm/actions/workflows/ci.yaml) runs on pushes and pull requests targeting `main` and supports manual runs.
It checks the minimum supported Bazel version and the version in `.bazelversion` on Ubuntu 24.04.
The integration job assembles a temporary system SDK from the pinned packages and builds the GPU tests without launching kernels.
The `conclusion` job combines the required checks into one status.

## Checks without a GPU

| Command | What it checks |
| --- | --- |
| `bazel test --config=hermetic //...` | Rule analysis, runtime and library queries, HIPRTC code generation and invalid kernel diagnostics |
| `bazel test //tests/analysis:all` | HIP compile actions, target architectures, header and define propagation, and rejected compiler options |
| `bash tests/e2e.sh hermetic` | Build the [consumer](../integration/consumer) in a fresh workspace, run its C++ and HIP tests, inspect shared and stub linkage, and reject duplicate SDK configuration |
| `bash integration/llvm/verify.sh` | Check that hermetic-llvm compiles and links HIP without the SDK compiler, then inspect single-architecture and fat binaries |
| `bash tools/validate.sh hermetic` | SDK selection, HIP runtime loading, and GPU code objects in single-architecture and fat binaries |
| `bash tests/negative.sh` | Diagnostics for missing or incomplete SDKs and invalid GPU targets |
| `bash tests/stub.sh` | Lazy loading, argument forwarding and missing-library behavior with a local test library |
| `bazel test --config=stub //tests/hipblaslt:extension_test` | Forward a matching C++ symbol and handle missing or incompatible hipBLASLt functions |
| `bash tests/matrix.sh both` | Library headers, shared and stub dependencies, and version queries for hipBLAS, rocBLAS, hipFFT and MIOpen |
| `bash tests/gpu.sh both --build-only` | Compile and link the numerical GPU tests without running them |

On a host without ROCm libraries in the loader's search path, use `CHECK_MISSING=1 bash tests/matrix.sh hermetic` to check stub error handling.

## GPU checks

See the [MI300X requirements](AMD-Developer-Cloud.md) for device and driver access.

- `bash tools/validate.sh both --gpu` runs vector addition from single-architecture and fat binaries and compares each element with the CPU calculation.
- `bash tests/gpu.sh` checks vector addition, rocPRIM, hipBLAS and hipFFT with the system SDK by default. The hipBLAS and hipFFT checks require GPU-specific library packages. With `hermetic` and shared linkage, the checks cover only vector addition and rocPRIM.
