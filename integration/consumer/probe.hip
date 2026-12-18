#include <hip/hip_runtime.h>

// Keep device code in the executable but exercise only the host runtime.
__global__ void increment(int* value) { *value += 1; }

int main() {
    int version = 0;
    return hipRuntimeGetVersion(&version) == hipSuccess && version > 0 ? 0 : 1;
}
