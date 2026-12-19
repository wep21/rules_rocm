# rules_rocm 0.1.0

Bazel rules for building HIP kernels and using ROCm libraries on Linux x86_64.
A single Bzlmod extension exposes the compiler, headers, device bitcode, runtime
and math libraries through `@rocm`. A CPU-only builder can generate code for
explicit AMD GPU targets.

## Build a HIP program

Use Bazel 9.3.2, a C++ toolchain, Python 3, Bash and binutils.

```bash
git clone https://github.com/wep21/rules_rocm.git
cd rules_rocm
bazel build --config=hermetic --config=mi300x //examples:vector_add
bazel test --config=hermetic //examples:runtime_test
```

Run `bazel-bin/examples/vector_add` on a host with an accessible `gfx942` GPU
and a compatible AMD driver. The runtime test only queries the HIP version.

## Use from another module

Clone `rules_rocm` next to the consuming project. Add the following to the
consumer's `MODULE.bazel` to use the checkout without a registry entry.

```starlark
bazel_dep(name = "rules_rocm", version = "0.1.0")
local_path_override(module_name = "rules_rocm", path = "../rules_rocm")
bazel_dep(name = "rules_cc", version = "0.2.17")

# Import @rocm to reference SDK libraries directly.
rocm = use_extension("@rules_rocm//rocm:extensions.bzl", "rocm")
rocm.toolkit(version = "10.2.0")
use_repo(rocm, "rocm")
```

The module registers its HIP toolchain. Only the root module selects the SDK.
To expose the same SDK under another name, use `use_repo(rocm, amd = "rocm")`.

A HIP library can supply kernels to an ordinary C++ binary.

```starlark
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_rocm//rocm:defs.bzl", "hip_library")

hip_library(
    name = "add",
    srcs = ["add.hip"],
    hdrs = ["add.h"],
    copts = ["-O3"],
)

cc_binary(
    name = "vector_add",
    srcs = ["main.cc"],
    deps = [":add"],
)
```

| Rule | Output |
| --- | --- |
| `hip_objects` | One position-independent object per HIP source. Link `@rules_rocm//rocm:hip_runtime` when consuming the objects directly. |
| `hip_library` | A library with `CcInfo` and the resolved HIP runtime for C++ or HIP consumers. |
| `hip_binary`, `hip_test` | A HIP executable or Bazel test linked by the selected C++ toolchain. |

All `srcs` are compiled as HIP. Put CPU-only translation units in C++ targets.
Use `hdrs`, `includes`, `defines`, `local_defines` and `deps` for header and
macro visibility. Each `copts` item is one compiler argument. Device functions
must be defined in the same translation unit as their callers. Compilation uses
`-fno-gpu-rdc`.

## SDK, linkage and GPU selection

Add these configurations to the consumer's `.bazelrc` to switch SDKs and
linkage without changing BUILD files. Separate output suffixes isolate the
SDK-specific headers.

```text
build:hermetic --@rules_rocm//rocm:mode=hermetic --platform_suffix=-rocm_hermetic
build:system --@rules_rocm//rocm:mode=system --platform_suffix=-rocm_system
build:shared --@rules_rocm//rocm:link_mode=shared
build:stub --@rules_rocm//rocm:link_mode=stub
build:mi300x --@rules_rocm//rocm:archs=gfx942
build:fat --@rules_rocm//rocm:archs=gfx90a,gfx942
```

- **Hermetic** is the default. Bazel downloads SHA-256-pinned AMD Core
  packages for Ubuntu 24.04 amd64 using the [TheRock manifest](rocm/private/therock.json).
  C++ targets can use `@rocm//hip` and `@rocm//hiprtc` without downloading
  AMD LLVM. HIP compilation pulls in the LLVM package for device bitcode
  and offload tools. Shared BLAS libraries also use its OpenMP runtime.
  Other [component groups](rocm/private/catalog.bzl) are fetched on demand.
- **System** uses `rocm.toolkit(toolkit_path = "...")`, then
  `--repo_env=ROCM_PATH=/absolute/sdk`, then `/opt/rocm`. The installation
  must supply the HIP development headers, AMD Clang and offload tools,
  device bitcode and versioned runtime libraries.
- **Shared** is the default. Executables link the selected SDK's shared libraries.
- **Stub** generates forwarding libraries from the selected SDK's C exports
  using `nm` and the bundled Python 3 generator.
  Keep the runfiles and point `ROCM_PATH` or `HIP_PATH` at a trusted installation
  at runtime. Without the real libraries, supported probes report missing
  devices or unavailable operations. The SDK is required at build time.
  The hipBLASLt stub also forwards `getAllAlgos`, `getIndexFromAlgo` and
  `matmulIsAlgoSupported` when the C++ signatures match. If the backend uses
  a different vector ABI, `getAllAlgos` returns `HIPBLAS_STATUS_NOT_SUPPORTED`.
- **Architectures** default to `gfx942`. A rule's nonempty `archs` list overrides
  the global setting. Explicit features such as `gfx942:xnack-` are supported.
  The rules reject `native`.

A root `rocm.toolkit` can also select a single SDK archive using `urls`,
`sha256` and an optional `strip_prefix`. The extracted prefix must have
`llvm/bin`, `include/hip`, `amdgcn/bitcode` and `lib`.

## Compile HIP with hermetic-llvm

The default `compiler=sdk` uses AMD Clang and works with a GCC host toolchain.
For a project that registers [hermetic-llvm](integration/llvm), add this line
to the consumer's `.bazelrc` to use its Clang for HIP as well.

```text
build:hermetic --@rules_rocm//rocm:compiler=cc
```

With a compatible Clang toolchain that supplies `lld` alongside its compiler,
the hermetic build links GPU code directly with that linker. It uses the AMD
SDK's HIP headers, runtime, bitcode and `clang-offload-bundler`. If the C++
toolchain does not expose a sibling `lld`, the driver uses the SDK offload
tools, which can invoke AMD Clang during device linking.

## Examples

| Target | Capability |
| --- | --- |
| [`//examples:vector_add`](examples/BUILD.bazel) | Launch a HIP kernel from C++ and compare the output with a host calculation. |
| [`//examples/hiprtc:compile`](examples/hiprtc) | Compile SAXPY at runtime for `gfx942` and inspect the GPU code object without a GPU. |
| [`//examples/hipblas:sgemm`](examples/hipblas) | Multiply column-major matrices and check each output element. |
| [`//examples/hipfft:fft`](examples/hipfft) | Compare a complex forward FFT with a direct DFT. |
| [`//examples/rocprim:reduce`](examples/rocprim) | Size temporary storage and reduce an array of integers on the GPU. |
| [`//examples/libraries:versions`](examples/libraries) | Query hipBLAS, rocBLAS, hipFFT and MIOpen versions and inspect loaded libraries. |

GPU math operations can require architecture-specific kernel packages.
Use a complete system installation or point the stubs at one.
For shared linkage, point rocBLAS and hipBLASLt at the installed kernel
catalogs because Bazel places the shared libraries in a separate directory.

```bash
export ROCM_PATH=/opt/rocm/core-10.2
export ROCBLAS_TENSILE_LIBPATH="$ROCM_PATH/lib/rocblas/library"
export HIPBLASLT_TENSILE_LIBPATH="$ROCM_PATH/lib/hipblaslt/library"
bazel run --config=system --repo_env=ROCM_PATH="$ROCM_PATH" //examples/hipblas:sgemm
bazel run --config=hermetic --config=stub //examples/hipfft:fft
```

## Library labels

Both `@rocm//hipblas` and `@rocm//:hipblas` select the same library.
Add the labels directly to `deps` in C++ or HIP targets.

| Group | Names under `@rocm//` |
| --- | --- |
| HIP and toolchain | `hip`, `amdhip64`, `hiprtc`, `hip_headers`, `hip_sdk`, `clang`, `compiler_files`, `device_libs` |
| Linear algebra | `hipblas`, `hipblaslt`, `rocblas`, `hipsolver`, `rocsolver`, `hipsparse`, `rocsparse` |
| FFT and deep learning | `hipfft`, `rocfft`, `miopen` |
| Headers | `hipcub`, `rocprim`, `rocthrust`, `hiprand_headers`, `rocrand_headers`, `amd_smi_headers`, `rocm_core_headers` |
| Tracing | `roctx64`, `roctx_headers` |

See the [external consumer](integration/consumer), [hermetic LLVM configuration](integration/llvm)
and [test commands](docs/verification.md).
