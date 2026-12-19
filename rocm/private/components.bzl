"""Declare core tools and libraries in the corresponding SDK repository."""

load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("//rocm:toolchain.bzl", "hip_toolchain")
load(":private/sdk_tree.bzl", "sdk_tree")
load(":private/stubs.bzl", "library", "missing_component")

def _files(patterns):
    return native.glob(patterns, allow_empty = True)

def _versioned(patterns):
    return [p for p in _files(patterns) if p.split(".so.")[-1].isdigit()]

def _headers(name, dirs, deps = []):
    files = _files(["sdk/include/" + d + "/**" for d in dirs])
    if not files:
        missing_component(name = name)
        return

    # All targets in this repository share sdk/include. The first dependency
    # adding it must also put the libc++ fix ahead of the original header.
    compat = _files(["compat/**"])
    cc_library(
        name = name,
        hdrs = files + (compat if "thrust" in dirs else []),
        includes = (["compat"] if compat else []) + ["sdk/include"],
        defines = ["__HIP_PLATFORM_AMD__=1"],
        deps = deps,
    )

def _llvm(core):
    llvm = "sdk/lib/llvm" if _files(["sdk/lib/llvm/bin/clang++*"]) else "sdk/llvm"
    native.filegroup(name = "device_libs", srcs = native.glob(["sdk/amdgcn/bitcode/*.bc"]))
    native.alias(name = "bitcode", actual = ":device_libs")
    native.filegroup(name = "clang", srcs = [llvm + "/bin/clang++"])

    # Clang's non-RDC driver only needs bitcode and the bundler from the SDK
    # when the active C++ toolchain already supplies Clang and lld.
    offload = [":device_libs", core + "hip_version"] + _files([
        llvm + "/bin/clang-offload-bundler",
        llvm + "/lib/libLLVM.so.*",
        llvm + "/lib/libclang-cpp.so.*",
        "sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_z.so.1",
        "sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_zstd.so.1",
    ])
    native.filegroup(name = "offload_files", srcs = offload)
    tools = _files([llvm + "/bin/" + n for n in [
        "clang",
        "clang++",
        "clang-linker-wrapper",
        "clang-offload-packager",
        "ld.lld",
        "llvm-offload-binary",
        "llvm-objcopy",
    ]] + [llvm + "/lib/clang/*/include/**"])
    native.filegroup(name = "compiler_files", srcs = [":offload_files"] + tools + _files([llvm + "/bin/lld"]))
    sdk_tree(name = "hip_sdk", srcs = [":offload_files", core + "sdk_headers"] + tools)
    cc_library(name = "omp", srcs = _files([llvm + "/lib/libomp.so"]))

def _core(compiler):
    native.filegroup(name = "hip_version", srcs = _files(["sdk/share/hip/version*", "sdk/.info/version*"]))
    native.filegroup(name = "sdk_headers", srcs = _files(["sdk/include/hip/**", "sdk/include/hsa/**"]))
    _headers("hip_headers", ["hip", "hsa"])
    _headers("rocm_core_headers", ["rocm-core"])

    # Only the libraries required by the pinned runtime; never glob all of sysdeps.
    runtime = _versioned(["sdk/lib/lib" + n + ".so.*" for n in ["hsa-runtime64", "amd_comgr", "rocprofiler-register", "rocm_kpack"]] +
                         ["sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_" + n + ".so.*" for n in ["drm", "drm_amdgpu", "elf", "liblzma", "numa", "z", "zstd"]])
    runtime += _files(["sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_bz2.so"])
    library("amdhip64", ":hip_headers", extra = runtime, error = 100)
    native.alias(name = "hip", actual = ":amdhip64")
    native.alias(name = "hip_runtime", actual = ":amdhip64")
    library("hiprtc", ":hip_headers", [":amdhip64"], error = 11)
    cc_library(name = "sqlite", srcs = _files(["sdk/lib/rocm_sysdeps/lib/librocm_sysdeps_sqlite3.so"]))
    hip_toolchain(
        name = "sdk_toolchain",
        clang = compiler + "clang",
        compiler_files = compiler + "compiler_files",
        offload_files = select({
            "@rules_rocm//rocm:system": None,
            "//conditions:default": compiler + "offload_files",
        }),
        runtime = ":hip_runtime",
    )

def _blas(core, compiler):
    _headers("roctx_headers", ["roctracer", "rocprofiler-sdk-roctx"])
    library("roctx64", ":roctx_headers", error = 0)
    _headers("hipblas_common", ["hipblas-common"], [core + "hip_headers"])
    _headers("blas_headers", ["hipblas", "hipblaslt", "rocblas", "rocsolver", "hipsolver"], [":hipblas_common"])
    library(
        "hipblaslt",
        ":blas_headers",
        [core + "amdhip64", compiler + "omp", ":roctx64"],
        extra = _versioned(["sdk/lib/lib" + n + ".so.*" for n in ["tensilelite-host", "origami", "rocroller"]]),
        error = 7,
    )
    library("rocblas", ":blas_headers", [":hipblaslt"], error = 2)
    library("rocsolver", ":blas_headers", [":rocblas"], error = 2)
    library("hipblas", ":blas_headers", [":rocsolver"], error = 7)
    library("hipsolver", ":blas_headers", [":rocsolver", "@rocm//:rocsparse", "@rocm//:host_math"], error = 7)

# Generated SDK repositories have fixed public target names.
# buildifier: disable=unnamed-macro
def declare_components(group):
    """Declare the components in one generated SDK repository.

    Args:
        group: A catalog group, or "all" for an SDK with a single prefix.
    """

    # Use the public proxy for dependencies in other groups so system and hermetic
    # can never select one another's runtime.
    core = ":" if group == "all" else "@rocm_hermetic//:"
    compiler = ":" if group == "all" else "@rocm_hermetic_llvm//:"
    if group in ["all", "core"]:
        _core(compiler)
    if group in ["all", "llvm"]:
        _llvm(core)
    if group in ["all", "blas"]:
        _blas(core, compiler)
    if group in ["all", "sparse"]:
        _headers("sparse_headers", ["hipsparse", "rocsparse"], [core + "hip_headers"])
        cc_library(name = "host_math", srcs = _versioned(["sdk/lib/host-math/lib/lib" + n + ".so.*" for n in [
            "amd",
            "camd",
            "ccolamd",
            "colamd",
            "rocm-openblas",
            "suitesparseconfig",
            "cholmod",
        ]]))
        library("rocsparse", ":sparse_headers", ["@rocm//:rocblas"], error = 2)
        library("hipsparse", ":sparse_headers", [":rocsparse"], error = 10)
    if group in ["all", "fft"]:
        _headers("fft_headers", ["hipfft", "rocfft"], [core + "hip_headers"])
        library("rocfft", ":fft_headers", [core + "hiprtc"])
        library("hipfft", ":fft_headers", [":rocfft"], error = 16)
    if group in ["all", "dnn"]:
        _headers("miopen_headers", ["miopen"], [core + "hip_headers"])
        library("miopen", ":miopen_headers", ["@rocm//:rocblas", core + "hiprtc", core + "sqlite"], soname = "MIOpen", error = 6)
    if group in ["all", "smi"]:
        _headers("amd_smi_headers", ["amd_smi", "oam"])
    if group in ["all", "ccl"]:
        _headers("rocprim", ["rocprim", "hipccl"], [core + "hip_headers"])
        _headers("hipcub", ["hipcub"], [":rocprim"])
        _headers("rocthrust", ["thrust"], [":rocprim"])
    if group in ["all", "rand"]:
        _headers("rocrand_headers", ["rocrand"], [core + "hip_headers"])
        _headers("hiprand_headers", ["hiprand"], [":rocrand_headers"])
