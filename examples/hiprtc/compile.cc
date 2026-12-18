#include <elf.h>
#include <hip/hiprtc.h>

#include <cstdio>
#include <cstring>
#include <string>

#include "examples/check.h"

constexpr char kSaxpy[] = R"(
extern "C" __global__ void saxpy(float a, const float* x, float* y, unsigned n) {
    unsigned i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) y[i] += a * x[i];
}
)";

bool compile(hiprtcProgram program, bool expect_error) {
    // An explicit target avoids querying a GPU on the build host.
    const char* options[] = {"--offload-arch=gfx942"};
    const auto status = hiprtcCompileProgram(program, 1, options);
    size_t size = 0;
    if (status != HIPRTC_SUCCESS) {
        if (!CHECK(hiprtcGetProgramLogSize(program, &size))) return false;
        std::string log(size + 1, '\0');
        if (size && !CHECK(hiprtcGetProgramLog(program, log.data()))) return false;
        if (expect_error && status == HIPRTC_ERROR_COMPILATION &&
            log.find("missing_value") != std::string::npos) return true;
        std::fprintf(stderr, "hiprtcCompileProgram failed (%d)\n%s", int(status), log.c_str());
        return false;
    }
    if (expect_error) {
        std::fprintf(stderr, "HIPRTC accepted invalid source\n");
        return false;
    }

    if (!CHECK(hiprtcGetCodeSize(program, &size))) return false;
    if (size < sizeof(Elf64_Ehdr)) {
        std::fprintf(stderr, "Truncated HIPRTC output (%zu bytes)\n", size);
        return false;
    }
    std::string code(size, '\0');
    if (!CHECK(hiprtcGetCode(program, code.data()))) return false;
    Elf64_Ehdr header;
    std::memcpy(&header, code.data(), sizeof(header));
    if (std::memcmp(header.e_ident, ELFMAG, SELFMAG) != 0 ||
        header.e_ident[EI_CLASS] != ELFCLASS64 || header.e_ident[EI_DATA] != ELFDATA2LSB ||
        header.e_type != ET_DYN || header.e_machine != EM_AMDGPU ||
        code.find("gfx942") == std::string::npos || code.find("saxpy.kd") == std::string::npos) {
        std::fprintf(stderr, "Expected a gfx942 ELF containing the saxpy kernel\n");
        return false;
    }
    return true;
}

bool check_source(const char* source, bool expect_error) {
    hiprtcProgram program{};
    if (!CHECK(hiprtcCreateProgram(&program, source, "saxpy.hip", 0, nullptr, nullptr))) return false;
    const bool ok = compile(program, expect_error);
    return CHECK(hiprtcDestroyProgram(&program)) && ok;
}

int main(int argc, char** argv) {
    if (!check_source(kSaxpy, false)) return 1;
    if (argc == 2 && std::strcmp(argv[1], "--check-invalid") == 0) {
        if (!check_source("__global__ void bad() { missing_value = 1; }", true)) return 1;
    }
    std::puts("PASS HIPRTC saxpy gfx942 AMDGPU ELF");
    return 0;
}
