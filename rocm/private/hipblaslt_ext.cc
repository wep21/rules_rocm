#include <hipblaslt/hipblaslt-ext.hpp>

extern "C" void* lookup_cpp_api(void* wrapper);

template <typename Function>
static Function resolve(Function wrapper) {
    return reinterpret_cast<Function>(lookup_cpp_api(reinterpret_cast<void*>(wrapper)));
}

namespace hipblaslt_ext {

hipblasStatus_t getAllAlgos(hipblasLtHandle_t handle, GemmType type,
                            hipblasOperation_t op_a, hipblasOperation_t op_b,
                            hipDataType a, hipDataType b, hipDataType c, hipDataType d,
                            hipblasComputeType_t compute,
                            std::vector<hipblasLtMatmulHeuristicResult_t>& results) {
    static const auto call = resolve(&getAllAlgos);
    if (!call) {
        results.clear();
        return HIPBLAS_STATUS_NOT_SUPPORTED;
    }
    return call(handle, type, op_a, op_b, a, b, c, d, compute, results);
}

int getIndexFromAlgo(hipblasLtMatmulAlgo_t& algo) {
    static const auto call = resolve(&getIndexFromAlgo);
    return call ? call(algo) : -1;
}

hipblasStatus_t matmulIsAlgoSupported(
    hipblasLtHandle_t handle, hipblasLtMatmulDesc_t desc, const void* alpha,
    hipblasLtMatrixLayout_t a, hipblasLtMatrixLayout_t b, const void* beta,
    hipblasLtMatrixLayout_t c, hipblasLtMatrixLayout_t d, hipblasLtMatmulAlgo_t& algo,
    size_t& workspace) {
    static const auto call = resolve(&matmulIsAlgoSupported);
    if (!call) return HIPBLAS_STATUS_NOT_SUPPORTED;
    return call(handle, desc, alpha, a, b, beta, c, d, algo, workspace);
}

}  // namespace hipblaslt_ext
