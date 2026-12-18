#include <hip/hip_runtime.h>
#include <cstdio>

int main() {
    int version = 0;
    const auto err = hipRuntimeGetVersion(&version);
    std::printf("HIP runtime=%d status=%d (no kernel launch)\n", version, int(err));
    return err == hipSuccess && version > 0 ? 0 : 1;
}
