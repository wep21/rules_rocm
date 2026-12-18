# MI300X requirements

Use a Linux x86_64 host or VM with an AMD Instinct MI300X (`gfx942`) and a driver compatible with the selected ROCm SDK. The user running Bazel needs read and write access to `/dev/kfd` and the GPU's `/dev/dri/renderD*` node.

For a system SDK, point `ROCM_PATH` at the installation containing HIP headers, AMD Clang and the runtime, such as `/opt/rocm/core-10.2`. Use `rocminfo` to check that the host can see a `gfx942` device.

[Run the GPU checks](verification.md#gpu-checks).
