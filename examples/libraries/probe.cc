#include <hipblas/hipblas.h>
#include <hipfft/hipfft.h>
#include <miopen/miopen.h>
#include <rocblas/rocblas.h>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>

int mappings(bool show) {
    std::ifstream maps("/proc/self/maps");
    std::string line;
    int loaded = 0;
    while (std::getline(maps,line)) {
        if (line.find("r-xp") == std::string::npos) continue;
        for (const char *lib : {"/libhipblas.so", "/librocblas.so", "/libhipfft.so", "/libMIOpen.so"}) {
            if (line.find(lib) != std::string::npos) {
                if (show) puts(line.substr(line.find('/')).c_str());
                ++loaded;
            }
        }
    }
    return loaded;
}

int main(int argc, char **argv) {
    int before = mappings(false);
    int blas = -1, fft = -1;
    char roc[128] = {};
    size_t x = 0, y = 0, z = 0;
    int a = hipblasGetProperty(HIPBLAS_MAJOR_VERSION, &blas);
    int b = rocblas_get_version_string(roc, sizeof(roc));
    int c = hipfftGetVersion(&fft);
    int d = miopenGetVersion(&x, &y, &z);
    printf("status=%d,%d,%d,%d hipBLAS=%d rocBLAS=%s hipFFT=%d MIOpen=%zu.%zu.%zu\n",
           a,b,c,d,blas,roc,fft,x,y,z);
    int loaded = mappings(true);
    if (a) puts(hipblasStatusToString(static_cast<hipblasStatus_t>(a)));
    if (b) puts(rocblas_status_to_string(static_cast<rocblas_status>(b)));
    if (d) puts(miopenGetErrorString(static_cast<miopenStatus_t>(d)));
    printf("mappings=%d -> %d\n", before, loaded);
    if (argc == 2 && !strcmp(argv[1], "--missing"))
        return !(a == 7 && b == 2 && c == 16 && d == 6 && loaded == before);
    return a || b || c || d || blas <= 0 || !roc[0] || fft <= 0 || !x || loaded < 4;
}
