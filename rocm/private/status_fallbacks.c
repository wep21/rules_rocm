// Integer error returns cannot stand in for pointers on missing libraries.
// These C helpers stay hidden by the generated linker script.
#define STATUS_STRING(fn) \
    const char* shim_fallback_##fn(int status) { \
        (void)status; return "ROCm library unavailable"; \
    }

STATUS_STRING(hipblasStatusToString)
STATUS_STRING(rocblas_status_to_string)
STATUS_STRING(miopenGetErrorString)
STATUS_STRING(hipsparseGetErrorName)
STATUS_STRING(hipsparseGetErrorString)
STATUS_STRING(rocsparse_get_status_name)
STATUS_STRING(rocsparse_get_status_description)
STATUS_STRING(hipGetCmdName)

const char* shim_fallback_rocsparse_error_get_message(const void* error) {
    (void)error;
    return "rocSPARSE unavailable";
}
const char* shim_fallback_hipKernelNameRef(const void* fn) {
    (void)fn;
    return "unknown";
}
const char* shim_fallback_hipKernelNameRefByPtr(const void* fn, void* stream) {
    (void)stream;
    return shim_fallback_hipKernelNameRef(fn);
}
void shim_fallback___hipGetPCH(const char** pch, unsigned int* size) {
    if (pch) *pch = 0;
    if (size) *size = 0;
}

STATUS_STRING(hipApiName)
STATUS_STRING(hiprtcGetErrorString)

const char* shim_fallback_hipGetErrorName(int status) {
    return status == 100 ? "hipErrorNoDevice" : "hipErrorUnknown";
}

const char* shim_fallback_hipGetErrorString(int status) {
    return status == 100 ? "No HIP device" : "HIP runtime unavailable";
}

int missing_hip_int(int* value) {
    if (value) *value = 0;
    return 100;  // hipErrorNoDevice
}

int shim_fallback_hiprtcVersion(int* major, int* minor) {
    if (major) *major = 0;
    if (minor) *minor = 0;
    return 11;  // HIPRTC_ERROR_INTERNAL_ERROR
}
