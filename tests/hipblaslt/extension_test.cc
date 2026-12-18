#include <hipblaslt/hipblaslt-ext.hpp>

#include <cstdlib>
#include <filesystem>

int main(int argc, char** argv) {
    if (argc != 2) return 1;
    const auto root = std::filesystem::path(argv[1]).parent_path().parent_path();
    if (setenv("ROCM_PATH", root.c_str(), 1) != 0) return 1;

    hipblasLtMatmulAlgo_t algo{};
    if (hipblaslt_ext::getIndexFromAlgo(algo) != 42) return 2;

    std::vector<hipblasLtMatmulHeuristicResult_t> results(1);
    const auto status = hipblaslt_ext::getAllAlgos(
        nullptr, hipblaslt_ext::GemmType::HIPBLASLT_GEMM, HIPBLAS_OP_N, HIPBLAS_OP_N,
        HIP_R_32F, HIP_R_32F, HIP_R_32F, HIP_R_32F, HIPBLAS_COMPUTE_32F, results);
    if (status != HIPBLAS_STATUS_NOT_SUPPORTED || !results.empty()) return 3;

    size_t bytes = 0;
    return hipblaslt_ext::matmulIsAlgoSupported(
        nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr,
        algo, bytes) == HIPBLAS_STATUS_NOT_SUPPORTED ? 0 : 4;
}
