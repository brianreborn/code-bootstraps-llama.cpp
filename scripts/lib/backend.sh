# shellcheck shell=sh
# Pick ONE GPU backend for the build from the hardware (never two unless asked).
#   FAMILIA_BACKEND=auto(default)|cpu|cuda|sm11|cuda-sm11-ptx|vulkan|metal
#   (GPU=off|auto|cuda|sm11|vulkan|metal still works)
# sm11 = GGML_SM11 (CUDA 6.5 driver API + PTX), not toolkit CUDA/nvcc.
# Sets BACKEND, BACKEND_REASON and, for CUDA toolkit builds, CUDA_ARCH.
backend_detect() {
  bd_req=${FAMILIA_BACKEND:-${GPU:-auto}}
  [ "$bd_req" = off ] && bd_req=cpu
  case "$bd_req" in cuda-sm11-ptx|cuda-sm11|sm11-ptx) bd_req=sm11 ;; esac
  CUDA_ARCH=""
  bd_nvcc=$(command -v nvcc 2>/dev/null || true)
  for c in "${CUDA_PATH:-}/bin/nvcc" "${CUDA_HOME:-}/bin/nvcc" /usr/local/cuda/bin/nvcc; do
    [ -z "$bd_nvcc" ] && [ -x "$c" ] && bd_nvcc=$c
  done
  NVCC=$bd_nvcc
  bd_nv_gpu=""
  command -v nvidia-smi >/dev/null 2>&1 && bd_nv_gpu=$(nvidia-smi --query-gpu=name,compute_cap --format=csv,noheader 2>/dev/null | head -n 1 || true)
  bd_vk=0
  if command -v glslc >/dev/null 2>&1 && { pkg-config --exists vulkan 2>/dev/null || [ -n "${VULKAN_SDK:-}" ]; } \
     && command -v vulkaninfo >/dev/null 2>&1 && vulkaninfo --summary >/dev/null 2>&1; then bd_vk=1; fi
  bd_other_gpu=""
  command -v lspci >/dev/null 2>&1 && bd_other_gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | grep -viE 'nvidia' | head -n 1 || true)
  case "$bd_req" in
    cpu) BACKEND=cpu; BACKEND_REASON="requested" ;;
    metal) BACKEND=metal; BACKEND_REASON="requested" ;;
    sm11)
      BACKEND=sm11; BACKEND_REASON="requested (GGML_SM11, driver API + PTX; set SM11_LIBCUDA if needed)" ;;
    cuda)
      [ -n "$bd_nvcc" ] || { echo "backend: cuda requested but nvcc not found (PATH, CUDA_PATH, CUDA_HOME)" >&2; return 1; }
      BACKEND=cuda; BACKEND_REASON="requested" ;;
    vulkan)
      [ "$bd_vk" = 1 ] || echo "backend: WARNING: vulkan requested but glslc/vulkan SDK/vulkaninfo not all found" >&2
      BACKEND=vulkan; BACKEND_REASON="requested" ;;
    auto)
      if [ "$(uname -s)" = Darwin ]; then BACKEND=metal; BACKEND_REASON="macOS"
      elif [ "$(uname -s)" = FreeBSD ] && { pciconf -lv 2>/dev/null | grep -q '0x0402.*8600'; [ -n "${SM11_LIBCUDA:-}" ] || [ -x /usr/local/lib/libcuda.so.1 ] || [ -x /usr/lib/libcuda.so.1 ]; }; then
        BACKEND=sm11; BACKEND_REASON="FreeBSD G84 8600 GT class + libcuda (SM11 PTX backend)"
      elif [ -n "$bd_nv_gpu" ] && [ -n "$bd_nvcc" ]; then BACKEND=cuda; BACKEND_REASON="NVIDIA GPU ($bd_nv_gpu) and CUDA toolkit ($bd_nvcc)"
      elif [ "$bd_vk" = 1 ] && { [ -n "$bd_other_gpu" ] || [ -n "$bd_nv_gpu" ]; }; then
        BACKEND=vulkan; BACKEND_REASON="GPU (${bd_other_gpu:-$bd_nv_gpu, no CUDA toolkit}) with Vulkan loader + glslc"
      else BACKEND=cpu; BACKEND_REASON="no NVIDIA GPU+CUDA toolkit and no usable Vulkan GPU+SDK"
      fi ;;
    *) echo "backend: unknown FAMILIA_BACKEND=$bd_req (auto|cpu|sm11|cuda|vulkan|metal)" >&2; return 1 ;;
  esac
  if [ "$BACKEND" = cuda ] && [ -n "$bd_nv_gpu" ]; then
    CUDA_ARCH=$(printf '%s\n' "$bd_nv_gpu" | awk -F', *' '{gsub(/\./,"",$2); print $2}')
  fi
  if [ "$BACKEND" = sm11 ] && [ -z "${SM11_LIBCUDA:-}" ] && [ -n "${CUDA_PATH:-}" ]; then
    for c in "$CUDA_PATH/lib64/libcuda.so.1" "$CUDA_PATH/lib/libcuda.so.1" "$CUDA_PATH/libcuda.so.1"; do
      if [ -f "$c" ]; then export SM11_LIBCUDA=$c; break; fi
    done
  fi
  echo "backend: $BACKEND ($BACKEND_REASON)${CUDA_ARCH:+, CMAKE_CUDA_ARCHITECTURES=$CUDA_ARCH}${SM11_LIBCUDA:+, SM11_LIBCUDA=$SM11_LIBCUDA}" >&2
}
