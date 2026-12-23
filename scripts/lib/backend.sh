# shellcheck shell=sh
# Pick ONE GPU backend for the build from the hardware (never two unless asked).
#   FAMILIA_BACKEND=auto(default)|cpu|cuda|sm11|cuda-sm11-ptx|vulkan|metal
#   (GPU=off|auto|cuda|sm11|vulkan|metal still works)
# sm11 = GGML_SM11 (CUDA 6.5 driver API + PTX), not toolkit CUDA/nvcc.
# Sets BACKEND, BACKEND_REASON, NVCC, CUDA_ARCH, and exports SM11_LIBCUDA when found.

# --- SM11 (G84 / CC 1.1) probes: PCI id, libcuda.so (driver API, not nvcc) ---

sm11_pci_legacy_nvidia() {
  # NVIDIA vendor 10de, G84 GeForce 8600 GT is device 0402; any pre-kepler legacy counts.
  if command -v pciconf >/dev/null 2>&1; then
    pciconf -lv 2>/dev/null | grep -E 'vendor=0x10de|device=0x0402|8600 GT|GeForce 8600|G84' >/dev/null 2>&1 && return 0
  fi
  if command -v lspci >/dev/null 2>&1; then
    lspci -nn 2>/dev/null | grep -iE 'nvidia|10de:' | grep -iE '0402|8600|G84|geforce 8[0-9]00' >/dev/null 2>&1 && return 0
  fi
  return 1
}

sm11_compute_cap_legacy() {
  # nvidia-smi present on some legacy Linux installs; CC 1.x cannot use modern GGML_CUDA.
  caps=""
  command -v nvidia-smi >/dev/null 2>&1 && \
    caps=$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -n 1 || true)
  [ -n "$caps" ] || return 1
  major=${caps%%.*}
  [ -n "$major" ] && [ "$major" -lt 2 ] 2>/dev/null
}

sm11_find_libcuda() {
  if [ -n "${SM11_LIBCUDA:-}" ] && [ -f "$SM11_LIBCUDA" ]; then
    printf '%s\n' "$SM11_LIBCUDA"
    return 0
  fi
  # shellcheck disable=SC2086
  set -f
  # FreeBSD hybrid: host copies under /compat/linux; runtime dlopen runs under nv-sglrun.
  if [ "$(uname -s 2>/dev/null)" = FreeBSD ]; then
    for c in \
      /compat/linux/usr/lib64/libcuda.so.1 \
      /compat/linux/usr/lib/libcuda.so.1 \
      /compat/linux/usr/lib64/libcuda.so \
      /compat/linux/usr/lib/libcuda.so
    do
      [ -f "$c" ] && { printf '%s\n' "$c"; set +f; return 0; }
    done
  fi
  for c in \
    /usr/local/lib/libcuda.so.1 \
    /usr/local/lib/libcuda.so \
    /usr/lib/libcuda.so.1 \
    /usr/lib/libcuda.so \
    /compat/linux/usr/lib/libcuda.so.1 \
    /compat/linux/usr/lib/libcuda.so \
    ${CUDA_PATH:+"$CUDA_PATH"/lib64/libcuda.so.1} \
    ${CUDA_PATH:+"$CUDA_PATH"/lib/libcuda.so.1} \
    ${CUDA_PATH:+"$CUDA_PATH"/libcuda.so.1} \
    ${CUDA_HOME:+"$CUDA_HOME"/lib64/libcuda.so.1} \
    ${CUDA_HOME:+"$CUDA_HOME"/lib/libcuda.so.1} \
    ${HOME:+"$HOME"/Projects/cuda-8600gt/c7jail/cuda-6.5/lib/libcuda.so.1} \
    ${HOME:+"$HOME"/Projects/cuda-8600gt/c7jail/cuda-6.5/lib64/libcuda.so.1}
  do
    [ -n "$c" ] || continue
    if [ -f "$c" ]; then
      printf '%s\n' "$c"
      set +f
      return 0
    fi
  done
  set +f
  if command -v ldconfig >/dev/null 2>&1; then
    c=$(ldconfig -r 2>/dev/null | awk '/libcuda\.so(\.1)? =>/ { print $NF; exit }')
    [ -n "$c" ] && [ -f "$c" ] && { printf '%s\n' "$c"; return 0; }
  fi
  return 1
}

sm11_runtime_ready() {
  sm11_find_libcuda >/dev/null 2>&1
}

sm11_auto_eligible() {
  if sm11_pci_legacy_nvidia; then
    return 0
  fi
  if sm11_compute_cap_legacy; then
    return 0
  fi
  if [ "$(uname -s)" = FreeBSD ] && command -v pciconf >/dev/null 2>&1; then
    pciconf -lv 2>/dev/null | grep -q 'vendor=0x10de' && return 0
  fi
  return 1
}

# FreeBSD: exporting SM11_LIBCUDA is not enough — launch llama-server under nv-sglrun
# (see ggml-sm11/README.md; serve.sh sets FAMILIA_LLAMA_WRAPPER when nv-sglrun is on PATH).
sm11_export_libcuda() {
  c=$(sm11_find_libcuda 2>/dev/null) || return 1
  export SM11_LIBCUDA=$c
  return 0
}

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

  # FAMILIA_BACKEND=cuda on a G84 box usually means "use the GPU" -> SM11, not nvcc.
  if [ "$bd_req" = cuda ]; then
    if { [ -z "$bd_nvcc" ] && sm11_auto_eligible; } || sm11_compute_cap_legacy; then
      bd_req=sm11
      echo "backend: cuda remapped -> sm11 (legacy GPU / no nvcc; GGML_SM11 not GGML_CUDA)" >&2
    fi
  fi

  case "$bd_req" in
    cpu) BACKEND=cpu; BACKEND_REASON="requested" ;;
    metal) BACKEND=metal; BACKEND_REASON="requested" ;;
    sm11)
      if sm11_export_libcuda; then
        BACKEND=sm11; BACKEND_REASON="requested (GGML_SM11, driver API + PTX)"
      else
        echo "backend: sm11 requested but libcuda.so not found (set SM11_LIBCUDA or CUDA_PATH)" >&2
        return 1
      fi
      ;;
    cuda)
      [ -n "$bd_nvcc" ] || { echo "backend: cuda requested but nvcc not found (PATH, CUDA_PATH, CUDA_HOME)" >&2; return 1; }
      BACKEND=cuda; BACKEND_REASON="requested" ;;
    vulkan)
      [ "$bd_vk" = 1 ] || echo "backend: WARNING: vulkan requested but glslc/vulkan SDK/vulkaninfo not all found" >&2
      BACKEND=vulkan; BACKEND_REASON="requested" ;;
    auto)
      if [ "$(uname -s)" = Darwin ]; then BACKEND=metal; BACKEND_REASON="macOS"
      elif sm11_auto_eligible && sm11_export_libcuda; then
        BACKEND=sm11
        BACKEND_REASON="legacy NVIDIA (G84/CC1.1 class) + libcuda (auto SM11)"
      elif [ -n "$bd_nv_gpu" ] && [ -n "$bd_nvcc" ] && ! sm11_compute_cap_legacy; then
        BACKEND=cuda; BACKEND_REASON="NVIDIA GPU ($bd_nv_gpu) and CUDA toolkit ($bd_nvcc)"
      elif [ "$bd_vk" = 1 ] && { [ -n "$bd_other_gpu" ] || [ -n "$bd_nv_gpu" ]; }; then
        BACKEND=vulkan; BACKEND_REASON="GPU (${bd_other_gpu:-$bd_nv_gpu, no CUDA toolkit}) with Vulkan loader + glslc"
      else BACKEND=cpu; BACKEND_REASON="no SM11 libcuda, no modern CUDA toolkit pair, no usable Vulkan"
      fi ;;
    *) echo "backend: unknown FAMILIA_BACKEND=$bd_req (auto|cpu|sm11|cuda|vulkan|metal)" >&2; return 1 ;;
  esac
  if [ "$BACKEND" = cuda ] && [ -n "$bd_nv_gpu" ]; then
    CUDA_ARCH=$(printf '%s\n' "$bd_nv_gpu" | awk -F', *' '{gsub(/\./,"",$2); print $2}')
  fi
  echo "backend: $BACKEND ($BACKEND_REASON)${CUDA_ARCH:+, CMAKE_CUDA_ARCHITECTURES=$CUDA_ARCH}${SM11_LIBCUDA:+, SM11_LIBCUDA=$SM11_LIBCUDA}" >&2
}