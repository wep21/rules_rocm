#pragma once
#include <hip/hip_runtime_api.h>
hipError_t launch_add(const int* a, const int* b, int* out, int n);
