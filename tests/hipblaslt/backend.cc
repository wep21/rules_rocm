#include <hipblaslt/hipblaslt-ext.hpp>

namespace hipblaslt_ext {

int getIndexFromAlgo(hipblasLtMatmulAlgo_t&) { return 42; }

// Same function name with an incompatible vector type. It must never be called.
hipblasStatus_t getAllAlgos(hipblasLtHandle_t, GemmType, hipblasOperation_t,
                            hipblasOperation_t, hipDataType, hipDataType, hipDataType,
                            hipDataType, hipblasComputeType_t, std::vector<int>&) {
    return HIPBLAS_STATUS_SUCCESS;
}

}  // namespace hipblaslt_ext
