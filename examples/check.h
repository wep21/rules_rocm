#pragma once

#include <cstdio>

// HIP and the math libraries used by these examples all return zero on success.
inline bool check_status(int status, const char* call) {
    if (status == 0) return true;
    std::fprintf(stderr, "%s failed (%d)\n", call, status);
    return false;
}

#define CHECK(call) check_status((call), #call)
