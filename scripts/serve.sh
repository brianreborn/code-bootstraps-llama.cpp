#!/bin/sh
# Start llama-server in router mode. Extra arguments go to every role.
# /bin/sh. Settings are environment variables; see the assignments below.
# Usage hints:
#   PORT=9932 sh scripts/serve.sh --args --etc          # set env, pass args
#   PROFILE=lowram 2 coder --ctx 65536                  # menu item ref: "2" = second model slot
#   HERMES_PY=/usr/local/bin/python3.12 HERMES_SP=/usr/local/lib/python3.12/site-packages sh scripts/serve.sh
#     # FreeBSD: override Python path and site-packages
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
# Snapshot process-environment context knobs before panel.env is sourced.
# Precedence: CLI flag > env > panel.env > preset default (16384 suggested).
ENV_CODER_CTX=${CODER_CTX-}
ENV_GENERAL_CTX=${GENERAL_CTX-}
ENV_CTX_SIZE=${CTX_SIZE-}
ENV_CTX=${CTX-}
FLAG_CODER_CTX=
FLAG_GENERAL_CTX=
FLAG_CTX_SIZE=
ctx_next=
if [ -f "$ROOT/.cache/panel.env" ]; then . "$ROOT/.cache/panel.env"; fi
panel_env_value() {
  # Read : "${KEY:=value}" from .cache/panel.env without using the sourced value.
  [ -f "$ROOT/.cache/panel.env" ] || return 0
  awk -v k="$1" '
    BEGIN { pat = "^: \"\\$\\{" k ":=" }
    $0 ~ pat {
      line = $0
      sub("^: \"\\$\\{" k ":=", "", line)
      sub("\\}\"$", "", line)
      print line
      exit
    }
  ' "$ROOT/.cache/panel.env"
}
PANEL_CODER_CTX=$(panel_env_value CODER_CTX)
PANEL_GENERAL_CTX=$(panel_env_value GENERAL_CTX)
PANEL_CTX_SIZE=$(panel_env_value CTX_SIZE)
PANEL_CTX=$(panel_env_value CTX)
. "$ROOT/lib/path.mk"   # abs_path
abspath() { abs_path "$1" "$ROOT"; }   # relative paths here are relative to $ROOT

HOST=${HOST:-127.0.0.1,::1} # 0.0.0.0 is IPv4 all interfaces; ::1 is IPv6 localhost; etc.
PORT=${PORT:-9931}
EMBED_PORT=${EMBED_PORT:-}
# MODELS_DIR, when set, replaces the models root. Unset: the shared GGUF store,
# then a checkout file of the same relative path (gguf_resolve).
MODELS_PRESET=${MODELS_PRESET:-$ROOT/config/models-preset.ini}
MANIFEST=${MANIFEST:-$ROOT/config/models-manifest.json}
PROFILE=${PROFILE:-auto}
MODELS_MAX=${MODELS_MAX:-}
CTX=${CTX:-}
CTX_SIZE=${CTX_SIZE:-}
CODER_CTX=
GENERAL_CTX=
PARALLEL=${PARALLEL:-}
. "$ROOT/scripts/lib/instance-key.sh"
API_KEY_FILE=$(instance_key_file "$PORT")
MCP_CONFIG=${MCP_CONFIG-$ROOT/config/mcp-servers.json}
# Starter MCP pack: picks with enabled:true there, or named in MCP_PICKS, are merged in.
MCP_STARTER=${MCP_STARTER-$ROOT/config/mcp-servers.starter.json}
MCP_PICKS=${MCP_PICKS-}
TOOLS=${TOOLS-auto}
TOOLS_FULL="read_file,file_glob_search,grep_search,exec_shell_command,write_file,edit_file,get_info"
TOOLS_LEAN="read_file,write_file,edit_file,exec_shell_command"
TOOLS_RUNTIME= # default = none: host executes directly
TOOLS_IMAGE=${TOOLS_IMAGE:-docker.io/library/python:3.12-slim@sha256:dddfd7e07f9d15aeeca61529320492139d21cac7f0070c00609243e51e4e0016}
WORKDIR=${WORKDIR:-$ROOT/workspace}
THREADS=${THREADS:-auto}
THREADS_BATCH=${THREADS_BATCH:-auto}
GPU_LAYERS=${GPU_LAYERS:-auto}
REPACK=${REPACK:-auto}
LOAD_MODE=${LOAD_MODE-}
LOCALE=${LOCALE:-auto}
LANGUAGE_MODE=${LANGUAGE_MODE:-native}
SWAP_CODER=${SWAP_CODER:-0}
# reasoning toggle (on|off|auto) for general+coder; REASONING_GENERAL / REASONING_CODER per role; empty: preset
REASONING=${REASONING:-}
# LANGUAGE_DIR, when set, is the only interpreter directory. Unset: store, then checkout.
LOG_FILE=${LOG_FILE:-$ROOT/.cache/server.log}

. "$ROOT/scripts/lib/common.sh"
. "$ROOT/scripts/lib/i18n.sh"
. "$ROOT/scripts/lib/gpu.sh"
. "$ROOT/scripts/lib/bindhost.sh"

MK_TAG=serve.sh; MK_ERR=""; . "$ROOT/lib/msg.mk"   # die, warn

ua_dir=$(mktemp -d)
UA_CACHE_RAM=""
ua_n=0
ms_next=0
for a in "$@"; do
  # Host context knobs are consumed here and not forwarded to llama-server.
  if [ -n "$ctx_next" ]; then
    case "$ctx_next" in
      ctx-size) FLAG_CTX_SIZE=$a ;;
      coder-ctx) FLAG_CODER_CTX=$a ;;
      general-ctx) FLAG_GENERAL_CTX=$a ;;
    esac
    ctx_next=
    continue
  fi
  case "$a" in
    --ctx-size|--ctx) ctx_next=ctx-size; continue ;;
    --ctx-size=*|--ctx=*) FLAG_CTX_SIZE=${a#*=}; continue ;;
    --coder-ctx) ctx_next=coder-ctx; continue ;;
    --coder-ctx=*) FLAG_CODER_CTX=${a#*=}; continue ;;
    --general-ctx) ctx_next=general-ctx; continue ;;
    --general-ctx=*) FLAG_GENERAL_CTX=${a#*=}; continue ;;
  esac
  # --set official|unimpeded (= MODEL_SET): the launcher's model set, not a llama-server flag
  if [ "$ms_next" = 1 ]; then MODEL_SET=$a; ms_next=0; continue; fi
  case "$a" in --set) ms_next=1; continue ;; --set=*) MODEL_SET=${a#--set=}; continue ;; esac
  # --turbo (= FAMILIA_TURBO=1): the metrics turbo button, not a llama-server flag
  case "$a" in --turbo) FAMILIA_TURBO=1; continue ;; --metrics) die "--metrics is set from config/metrics.json; use --turbo to turn metrics off" ;; esac
  case "$(arg_name "$a")" in --cache-ram|-cram) UA_CACHE_RAM=1 ;; esac
  case "$(arg_name "$a")" in
    --tools|--tools-runtime|-ag|--agent|--no-agent|--mcp-*|--ui-mcp-proxy|--webui-mcp-proxy|\
    --no-ui-mcp-proxy|--no-webui-mcp-proxy|--api-key|--api-key-file)
      echo "serve.sh: argument '$a' is not allowed here; use the TOOLS / TOOLS_RUNTIME / MCP_CONFIG / API_KEY_FILE variables" >&2
      exit 1 ;;
    -m|--model|-mu|--model-url|-dr|--docker-repo|-hf|-hfr|--hf-repo|-hff|--hf-file|-hfd|-hfrd|--hf-repo-draft|\
    -hfv|-hfrv|--hf-repo-v|-hffv|--hf-file-v|-mv|--model-vocoder|-md|--model-draft|--spec-draft-model|--spec-draft-hf|\
    --models-dir|--models-preset|--lora|--lora-scaled|--control-vector|--control-vector-scaled|\
    -mm|--mmproj|-mmu|--mmproj-url|-a|--alias|--path|--media-path|--embd-*-default|--fim-*-default|--fim-*-spec|--gpt-oss-*-default|--vision-*-default)
      echo "serve.sh: argument '$a' is not allowed here: the models come from config/models-manifest.json and MODELS_PRESET" >&2
      exit 1 ;;
    --host|--port|--reuse-port)
      echo "serve.sh: argument '$a' is not allowed here; set HOST= / PORT= instead" >&2
      exit 1 ;;
    --rpc)
      echo "serve.sh: argument '$a' is not allowed here" >&2
      exit 1 ;;
    --log-file|--log-disable|-lv|--verbosity|--log-verbosity)
      echo "serve.sh: argument '$a' is not allowed here; serve.sh reads LOG_FILE" >&2
      exit 1 ;;
  esac
  ua_n=$((ua_n + 1))
  printf '%s' "$a" > "$ua_dir/$ua_n"
done
[ "$ms_next" = 0 ] || die "--set needs official or unimpeded"
[ -z "$ctx_next" ] || die "--$ctx_next needs a token count"
MS_TAG=serve.sh; . "$ROOT/scripts/lib/modelset.sh"; model_set_check
if [ "$ua_n" -gt 0 ]; then
  echo "serve.sh: extra llama-server arguments apply to EVERY role (general, coder, decision)" >&2
fi

BIN=${LLAMA_SERVER:-}
if [ -z "$BIN" ]; then
  rel=""
  [ -s "$ROOT/.cache/llama-server.path" ] && rel=$(cat "$ROOT/.cache/llama-server.path")
  # A source build lands in llama.cpp/build. The build-* packs sort first and
  # are older checkouts, so the first match kept serving a stale UI. Use the
  # newest executable among the packs, the in-tree build, and the path
  # fetch-llama.sh recorded.
  newest=""
  newest_m=0
  for b in "$ROOT"/build-*/bin/llama-server "$ROOT"/build/bin/llama-server "$ROOT"/llama.cpp/build/bin/llama-server "$rel"; do
    [ -x "$b" ] || continue
    case "$b" in *"build-*/bin"*) continue ;; esac
    if m=$(stat -c %Y "$b" 2>/dev/null); then
      :
    else
      m=$(stat -f %m "$b")
    fi
    if [ -z "$newest" ] || [ "$m" -gt "$newest_m" ]; then
      newest=$b
      newest_m=$m
    fi
  done
  BIN=$newest
fi
[ -n "$BIN" ] && [ -x "$BIN" ] || die "llama-server not found: run scripts/fetch-llama.sh or scripts/build-*.sh, or set LLAMA_SERVER"
BIN=$(abspath "$BIN")

OS=$(uname -s)
IS_ANDROID=0
case "${PREFIX:-}" in *com.termux*) IS_ANDROID=1 ;; esac
[ -n "${ANDROID_ROOT:-}" ] && IS_ANDROID=1

# FreeBSD: detect Python and hermes paths the way mk scripts do (ports use /usr/local).
# HERMES_PY, HERMES_SP, HERMES_BIN can be overridden; otherwise we probe.
if [ "$OS" = FreeBSD ]; then
  : "${HERMES_PY:=$(command -v python3 2>/dev/null || echo /usr/local/bin/python3.12)}"
  : "${HERMES_SP:=$(python3 -c 'import site; print(site.getsitepackages()[0])' 2>/dev/null || echo /usr/local/lib/python3.12/site-packages)}"
  : "${HERMES_BIN:=$(command -v hermes 2>/dev/null || true)}"
fi

mem_total_mb() {
  if [ "$OS" = Darwin ]; then echo $(( $(sysctl -n hw.memsize) / 1048576 ))
  elif [ "$OS" = FreeBSD ]; then echo $(( $(sysctl -n hw.physmem) / 1048576 ))
  elif [ -r /proc/meminfo ]; then awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo
  else echo 0; fi
}
mem_avail_mb() {
  if [ -r /proc/meminfo ]; then awk '/^MemAvailable:/ {print int($2/1024); f=1} END {if (!f) print 0}' /proc/meminfo
  else echo 0; fi
}
MEM_MB=${MEM_TOTAL_MB:-$(mem_total_mb)}
AVAIL_MB=${MEM_AVAIL_MB:-$(mem_avail_mb)}
[ "$AVAIL_MB" -gt 0 ] || [ "$MEM_MB" -le 0 ] || AVAIL_MB=$((MEM_MB - 2048))

logical_cpus() {
  if [ "$OS" = Darwin ]; then sysctl -n hw.logicalcpu
  else getconf _NPROCESSORS_ONLN; fi
}
physical_cores() {
  if [ "$OS" = Darwin ]; then
    sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.physicalcpu
    return
  fi
  n=$(
    for d in /sys/devices/system/cpu/cpu[0-9]*/topology; do
      if [ -r "$d/core_id" ]; then
        pkg=$(cat "$d/physical_package_id" 2>/dev/null || echo 0)
        echo "$pkg:$(cat "$d/core_id")"
      fi
    done | sort -u | wc -l
  )
  n=$(printf '%s' "$n" | tr -d ' ')
  if [ "$n" -gt 0 ]; then echo "$n"; else logical_cpus; fi
}

BIG=""
CPU_CAPS=""
if [ "$IS_ANDROID" = 1 ] || [ "$(uname -m)" = aarch64 ]; then
  BIG=$(big_cores || true)
  CPU_CAPS=$(cat /sys/devices/system/cpu/cpu[0-9]*/cpu_capacity 2>/dev/null | tr '\n' ' ' || true)
  if [ -n "$CPU_CAPS" ]; then CPU_CAPS="cpu_capacity $CPU_CAPS"
  else
    CPU_CAPS=$(cat /sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq 2>/dev/null | tr '\n' ' ' || true)
    CPU_CAPS=${CPU_CAPS:+max_freq $CPU_CAPS}
  fi
fi
if [ "$THREADS" = auto ]; then
  if [ -n "$BIG" ]; then THREADS=$BIG; THREADS_SRC="big cores"
  else THREADS=$(physical_cores); THREADS_SRC="physical cores"; fi
else THREADS_SRC=THREADS; fi
if [ "$THREADS_BATCH" = auto ]; then
  if [ -n "$BIG" ]; then THREADS_BATCH=$BIG; else THREADS_BATCH=$(logical_cpus); fi
fi

weak_cpu() {
  cores=${BIG:-$(physical_cores)}
  case "$cores" in
    ''|*[!0-9]*) ;;
    *) [ "$cores" -le 2 ] && { echo "$cores CPU cores"; return 0; } ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64|i?86)
      if [ -r /proc/cpuinfo ]; then
        awk '{for(i=1;i<=NF;i++) if($i=="avx2") found=1} END{exit !found}' /proc/cpuinfo || { echo "no AVX2"; return 0; }
      elif [ "$OS" = Darwin ]; then
        sysctl -n machdep.cpu.leaf7_features 2>/dev/null | tr ' ' '\n' | grep -i '^avx2$' >/dev/null || { echo "no AVX2"; return 0; }
      fi
      ;;
  esac
  return 1
}
WEAK=$(weak_cpu || true)
if [ "$PROFILE" = auto ]; then
  if [ "$MEM_MB" -gt 0 ] && [ "$MEM_MB" -lt 6900 ]; then PROFILE=lowram; PROFILE_WHY="auto: ${MEM_MB} MB RAM"
  elif [ "$AVAIL_MB" -gt 0 ] && [ "$AVAIL_MB" -lt 2048 ]; then PROFILE=lowram; PROFILE_WHY="auto: only ${AVAIL_MB} MB RAM free"
  elif [ "$IS_ANDROID" = 1 ]; then PROFILE=moderate; PROFILE_WHY="auto: Android, ${MEM_MB} MB RAM"
  elif [ "$AVAIL_MB" -gt 0 ] && [ "$AVAIL_MB" -lt 6500 ]; then PROFILE=moderate; PROFILE_WHY="auto: ${AVAIL_MB} MB RAM free"
  else PROFILE=default; PROFILE_WHY="auto: ${MEM_MB} MB RAM, ${AVAIL_MB} MB free"; fi
  if [ -n "$WEAK" ]; then
    warn "$(t "this CPU is slow; operations may take longer")"
  fi
else
  PROFILE_WHY="PROFILE=$PROFILE"
  if [ -n "$WEAK" ] && [ "$PROFILE" != lowram ]; then
    warn "$(t "this CPU is slow for the chosen profile")"
  fi
fi
# SIZING (per host; .cache/panel.env or the environment): monolithic favors fewer loaded models;
# distributed favors more concurrent slots and fewer loaded models. Context defaults to 16384
# for general and coder (suggested for memory-constrained hosts) and is a per-host knob.
SIZING=${SIZING:-monolithic}
case "$SIZING" in
  monolithic) ;;
  distributed)
    DIST_BASE="*.kv-unified=true *.parallel=2 *.ctx-size=16384 *.kv-unified-per-slot=16384 *.stop-timeout=10 general.ctx-size=16384 coder.ctx-size=16384 decision.parallel=2 decision.ctx-size=16384 decision.kv-unified-per-slot=8192 decision.batch-size=8192 decision.ubatch-size=8192 embed.ctx-size=8192 embed.batch-size=8192 embed.ubatch-size=8192 language.ctx-size=16384"
    DIST_SMALL="coder.parallel=1 general.parallel=1 decision.parallel=1 language.parallel=1"
    ;;
  *) die "unknown SIZING=$SIZING (monolithic|distributed)" ;;
esac
if [ "$SIZING" = distributed ]; then
case "$PROFILE" in
  default) MODELS_MAX=${MODELS_MAX:-2}; RESIDENT=1; OVERLAY="$DIST_BASE decision.load-on-startup=true" ;;
  moderate) MODELS_MAX=${MODELS_MAX:-2}; RESIDENT=1
    OVERLAY="$DIST_BASE $DIST_SMALL coder.ctx-size=16384 decision.load-on-startup=true" ;;
  lowram) MODELS_MAX=${MODELS_MAX:-2}; RESIDENT=0; OVERLAY="$DIST_BASE $DIST_SMALL" ;;
  *) die "unknown PROFILE=$PROFILE (auto|lowram|moderate|default)" ;;
esac
else
case "$PROFILE" in
  default) MODELS_MAX=${MODELS_MAX:-2}; RESIDENT=1; OVERLAY="decision.load-on-startup=true" ;;
  moderate)
    MODELS_MAX=${MODELS_MAX:-4}; RESIDENT=1
    OVERLAY="coder.parallel=1 coder.ctx-size=16384 general.parallel=1 general.ctx-size=16384 decision.parallel=1 decision.ctx-size=8192 language.parallel=1 language.ctx-size=16384"
    ;;
  # No forcing extra models like decision on low-RAM systems. Let them decide.
  lowram)
    MODELS_MAX=${MODELS_MAX:-2}; RESIDENT=0
    OVERLAY="coder.parallel=1 coder.ctx-size=16384 general.parallel=1 general.ctx-size=16384 decision.parallel=1 decision.ctx-size=8192 language.parallel=1 language.ctx-size=16384"
    ;;
  *) die "unknown PROFILE=$PROFILE (auto|lowram|moderate|default)" ;;
esac
fi
num_ok() {
  case "$2" in
    ''|*[!0-9]*) die "$1=$2: want a whole number from $3 to $4" ;;
  esac
  if [ "$2" -lt "$3" ] || [ "$2" -gt "$4" ]; then die "$1=$2: want a whole number from $3 to $4"; fi
}
ov_set() {
  ov_o=""
  for ov_x in $OVERLAY; do
    [ "${ov_x%%=*}" = "$1" ] || ov_o="$ov_o$ov_x "
  done
  OVERLAY="${ov_o}$1=$2"
}
ov_in=$OVERLAY; OVERLAY=""   # one entry per key, the last wins (distributed: base, then profile)
for ov_y in $ov_in; do ov_set "${ov_y%%=*}" "${ov_y#*=}"; done
num_ok MODELS_MAX "$MODELS_MAX" 1 8
ROUTER_MAX=$((MODELS_MAX + RESIDENT))
TUNED=""
pick_ctx() {
  # $1 specific flag, $2 both flag, $3 specific env, $4 both env, $5 specific panel, $6 both panel
  if [ -n "$1" ]; then printf '%s\n' "$1"
  elif [ -n "$2" ]; then printf '%s\n' "$2"
  elif [ -n "$3" ]; then printf '%s\n' "$3"
  elif [ -n "$4" ]; then printf '%s\n' "$4"
  elif [ -n "$5" ]; then printf '%s\n' "$5"
  elif [ -n "$6" ]; then printf '%s\n' "$6"
  fi
}
ENV_BOTH=${ENV_CTX_SIZE:-$ENV_CTX}
PANEL_BOTH=${PANEL_CTX_SIZE:-$PANEL_CTX}
CODER_CTX=$(pick_ctx "$FLAG_CODER_CTX" "$FLAG_CTX_SIZE" "$ENV_CODER_CTX" "$ENV_BOTH" "$PANEL_CODER_CTX" "$PANEL_BOTH")
GENERAL_CTX=$(pick_ctx "$FLAG_GENERAL_CTX" "$FLAG_CTX_SIZE" "$ENV_GENERAL_CTX" "$ENV_BOTH" "$PANEL_GENERAL_CTX" "$PANEL_BOTH")
if [ -n "$CODER_CTX" ]; then num_ok CODER_CTX "$CODER_CTX" 1 2147483647
  ov_set coder.ctx-size "$CODER_CTX"; ov_set coder.kv-unified-per-slot "$CODER_CTX"; TUNED="$TUNED CODER_CTX=$CODER_CTX"; fi
if [ -n "$GENERAL_CTX" ]; then num_ok GENERAL_CTX "$GENERAL_CTX" 1 2147483647
  ov_set general.ctx-size "$GENERAL_CTX"; ov_set general.kv-unified-per-slot "$GENERAL_CTX"; TUNED="$TUNED GENERAL_CTX=$GENERAL_CTX"; fi
if [ -n "$PARALLEL" ]; then num_ok PARALLEL "$PARALLEL" 1 16; ov_set coder.parallel "$PARALLEL"; TUNED="$TUNED PARALLEL=$PARALLEL"; fi
# Prompt cache (issue #16): one coder prompt state is about 490 MiB at 25k tokens. This is a
# per-generation-role limit. Divide the free-RAM ceiling between general and coder so their
# combined default cache stays at or below a quarter of free RAM. Decision stays uncached.
# CACHE_RAM (MiB, 0 = off) or an explicit --cache-ram argument wins.
CACHE_RAM_MIB=""
if [ -n "$UA_CACHE_RAM" ]; then :
elif [ -n "${CACHE_RAM:-}" ]; then num_ok CACHE_RAM "$CACHE_RAM" 0 1048576
  CACHE_RAM_MIB=$CACHE_RAM; TUNED="$TUNED CACHE_RAM=$CACHE_RAM"
else
  case "$PROFILE" in lowram) CACHE_RAM_MIB=768 ;; moderate) CACHE_RAM_MIB=1024 ;; *) CACHE_RAM_MIB=2048 ;; esac
  if [ "$AVAIL_MB" -gt 0 ] && [ $((AVAIL_MB / 8)) -lt "$CACHE_RAM_MIB" ]; then CACHE_RAM_MIB=$((AVAIL_MB / 8)); fi
  if [ "$CACHE_RAM_MIB" -lt 512 ]; then
    warn "prompt cache limited to ${CACHE_RAM_MIB} MiB by free RAM; a long coder prompt (about 500 MiB) will not be cached"
  fi
fi
[ -n "$CACHE_RAM_MIB" ] && { ov_set "general.cache-ram" "$CACHE_RAM_MIB"; ov_set "coder.cache-ram" "$CACHE_RAM_MIB"; }
# Language and decision stay as the preset wrote them. A locale section's reasoning = off
# would otherwise win over this overlay when that role is swapped in.
# Reasoning toggle per role: REASONING_GENERAL / REASONING_CODER, else REASONING, else the preset.
for rs_role in general coder; do
  case $rs_role in general) rs_v=${REASONING_GENERAL:-$REASONING} ;; *) rs_v=${REASONING_CODER:-$REASONING} ;; esac
  case "$rs_v" in
    "") ;;
    on|off|auto) ov_set "$rs_role.reasoning" "$rs_v" ;;
    *) die "unknown REASONING=$rs_v for $rs_role (on|off|auto)" ;;
  esac
done
# mmap is the cross-platform default so identical GGUF files can use OS file-backed sharing.
# Explicit LOAD_MODE remains available when a host has a measured reason to pin/read differently.
if [ -n "$LOAD_MODE" ]; then
  ov_set general.load-mode "$LOAD_MODE"
  ov_set coder.load-mode "$LOAD_MODE"
  ov_set decision.load-mode "$LOAD_MODE"
fi
if [ "$REPACK" = auto ]; then
  if { [ "$MEM_MB" -gt 0 ] && [ "$MEM_MB" -lt 32768 ]; } || { [ "$AVAIL_MB" -gt 0 ] && [ "$AVAIL_MB" -lt 24576 ]; }; then
    REPACK=off
  else
    REPACK=on
  fi
fi
for rp_role in general coder decision; do
  case $rp_role in
    general) rp_v=${REPACK_GENERAL:-} ;;
    coder)   rp_v=${REPACK_CODER:-} ;;
    *)       rp_v=${REPACK_DECISION:-} ;;
  esac
  case $rp_v in
    off|0|false|no) ov_set "$rp_role.no-repack" true ;;
    on|1|true|yes)  ov_set "$rp_role.repack" 1 ;;
  esac
done
if [ "$TOOLS" = auto ]; then
  TOOLS=full
fi
TOOLS_SET=$TOOLS
case "$TOOLS" in
  full) TOOLS=$TOOLS_FULL ;;
  lean) TOOLS=$TOOLS_LEAN ;;
esac

system_locale() {
  sl=""
  if [ "$IS_ANDROID" = 1 ] && command -v getprop >/dev/null 2>&1; then
    sl=$(getprop persist.sys.locale 2>/dev/null || true)
    [ -n "$sl" ] || sl=$(getprop ro.product.locale 2>/dev/null || true)
  fi
  if [ -z "$sl" ] && [ "$OS" = Darwin ]; then sl=$(defaults read -g AppleLocale 2>/dev/null || true); fi
  [ -n "$sl" ] || sl=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
  printf '%s\n' "$sl"
}
if [ "$LOCALE" = auto ]; then
  LOCALE_SRC="system: $(system_locale)"
  LANG_CODE=$(norm_lang "$(system_locale)")
else
  LOCALE_SRC=LOCALE
  LANG_CODE=$(norm_lang "$LOCALE")
fi

MODELS_PRESET=$(abspath "$MODELS_PRESET")
MANIFEST=$(abspath "$MANIFEST")
if [ -n "${MODELS_DIR:-}" ]; then MODELS_DIR=$(abspath "$MODELS_DIR"); fi
if [ -n "${LANGUAGE_DIR:-}" ]; then LANGUAGE_DIR=$(abspath "$LANGUAGE_DIR"); fi
[ -f "$MODELS_PRESET" ] || die "MODELS_PRESET=$MODELS_PRESET not found"
[ -f "$MANIFEST" ] || die "MANIFEST=$MANIFEST not found"
MODE=$LANGUAGE_MODE
case "$MODE" in
  auto) MODE=native ;;
  native|swap|interpret|off) ;;
  *) die "unknown LANGUAGE_MODE=$MODE (native|swap|interpret|off)" ;;
esac

tab=$(printf '\t')
manifest_rows() { awk -v match_kv="$1" -v fields="file sha256 dir" -f "$ROOT/scripts/lib/manifest.awk" "$MANIFEST"; }
manifest_sha() { manifest_rows "" | awk -F '\t' -v f="$1" '$1 == f { print $2; exit }'; }
verify_model() {
  vm_stamp="$ROOT/.cache/verified/$2"
  if [ "${FULL_VERIFY:-0}" != 1 ] && stamp_ok "$vm_stamp" "$1"; then return 0; fi
  echo "serve.sh: checking the sha256 of $1" >&2
  vm_got=$(sha256_of "$1")
  [ "$vm_got" = "$2" ] || die "sha256 mismatch for $1 (got $vm_got, want $2)"
  mkdir -p "$ROOT/.cache/verified"
  stamp_add "$vm_stamp" "$1"
}
check_model() {
  cm_sha=$(manifest_sha "$(basename "$1")")
  if [ -n "$cm_sha" ]; then verify_model "$1" "$cm_sha"
  else warn "$2: $1 is not in $MANIFEST, so its sha256 is not checked"; fi
}
# chat_template_for GGUF: the repo chat template a manifest model must be served with
# (manifest chat_template_sha256; its GGUF template differs, familia #51), fetched next to
# the model by fetch-models.sh as <model>.chat-template.jinja. Empty when the GGUF's own is used.
chat_template_for() {
  ct_sha=$(awk -v match_kv="" -v fields="file chat_template_sha256" -f "$ROOT/scripts/lib/manifest.awk" "$MANIFEST" |
           awk -F '\t' -v f="$(basename "$1")" '$1 == f { print $2; exit }')
  case "$ct_sha" in ""|-) return 0 ;; esac
  ct_path="${1%.gguf}.chat-template.jinja"
  if [ ! -f "$1" ] && is_pending "$1"; then printf '%s' "$ct_path"; return 0; fi
  [ -f "$ct_path" ] || die "$(basename "$1") needs its repo chat template ($ct_path, sha256 $ct_sha): run scripts/fetch-models.sh again"
  verify_model "$ct_path" "$ct_sha"
  printf '%s' "$ct_path"
}
section_value() {
  sv=$(awk -v want="$1" -v key="$2" '/^\[/ { sec = substr($0, 2, index($0, "]") - 2); next }
        sec == want && $0 ~ ("^" key "[ \t]*=") { sub(/^[^=]*=[ \t]*/, ""); sub(/[ \t\r]+$/, ""); print; exit }' "$MODELS_PRESET")
  if [ -z "$sv" ] || [ "${sv#/}" != "$sv" ]; then printf '%s' "$sv"; return 0; fi
  case "$sv" in
    models/*|models-optional/*|models-inactive/*) gguf_resolve "$sv"; return ;;
  esac
  printf '%s' "$ROOT/$sv"
}
# model_set_path ROLE: the MODEL_SET pick for ROLE (config/model-sets.json) when it is installed,
# sha256-checked. unimpeded falls through to the manifest order (its picks are the defaults);
# official must not fall back to an uncensored default, so a missing file is pending or an error.
model_set_path() {
  ms_sp=$(model_set_pick "$1"); [ -n "$ms_sp" ] || return 1
  ms_row=$(awk -v match_kv="pick=${ms_sp%%"$tab"*} role=${ms_sp#*"$tab"}" -v fields="file sha256 dir" -f "$ROOT/scripts/lib/manifest.awk" "$MANIFEST" | head -n 1)
  [ -n "$ms_row" ] || return 1
  IFS=$tab read -r ms_f ms_sha ms_dir <<MSROW
$ms_row
MSROW
  [ "$ms_dir" = "-" ] && ms_dir="models/${ms_sp#*"$tab"}"
  ms_path=$(gguf_resolve "$ms_dir/$ms_f")
  if [ -f "$ms_path" ]; then verify_model "$ms_path" "$ms_sha"; printf '%s' "$ms_path"; return 0; fi
  [ "$MODEL_SET" = official ] || return 1
  if [ "${MODELS_PENDING_OK:-0}" = 1 ] && [ "$1" != general ] && [ "$1" != embed ]; then
    mkdir -p "$ROOT/.cache"
    printf '%s\t%s\t%s\n' "$1" "$ms_path" "$ms_sha" >> "$ROOT/.cache/pending-models"
    echo "serve.sh: the $1 role's model $ms_f is still downloading; it hot-adds when done" >&2
    printf '%s' "$ms_path"; return 0
  fi
  [ "$1" = embed ] && { warn "MODEL_SET=official: $ms_f (embed) is not installed: scripts/fetch-models.sh --set official"; printf ''; return 0; }
  die "MODEL_SET=official: the $1 role's model $ms_f is not installed: run scripts/fetch-models.sh --set official" 3
}
role_model() {
  # MODEL_GENERAL / MODEL_CODER / MODEL_DECISION: a GGUF path for that role (startup recovery
  # menu, cockpit, or by hand). It wins over the preset and manifest.
  rm_var=MODEL_$(printf '%s' "$1" | tr a-z A-Z)
  eval "rm_ov=\${$rm_var:-}"
  if [ -n "$rm_ov" ]; then
    [ -f "$rm_ov" ] || die "$rm_var=$rm_ov: file not found"
    check_model "$rm_ov" "$rm_var"; printf '%s' "$rm_ov"; return 0
  fi
  rm_rows=$(mktemp)
  manifest_rows "role=$1" > "$rm_rows"
  f=$(section_value "$1" model)
  if [ -n "$f" ]; then
    [ -f "$f" ] || die "[$1] model = $f in $MODELS_PRESET: file not found"
    check_model "$f" "[$1] model"
    printf '%s' "$f"
    rm -f "$rm_rows"
    return 0
  fi
  set_path=$(model_set_path "$1") || [ $? = 1 ] || exit 1   # 1 = no set pick here; other = died
  if [ -n "$set_path" ]; then printf '%s' "$set_path"; rm -f "$rm_rows"; return 0; fi
  # dir "-" = models/<role>/; dir "models/<other role>" = share that role's file (one download
  # serves two roles with different parameter profiles, e.g. chat + coder on one model).
  # The role's own folder wins: a model the user installed there (fetch-models --fallback,
  # --step-up) must not be shadowed by the shared default in the other role's folder.
  for rm_pass in own shared; do
    while IFS=$tab read -r f sha dir; do
      case "$rm_pass:$dir" in
        own:-) rm_path=$(gguf_resolve "models/$1/$f") ;;
        shared:models/*) rm_path=$(gguf_resolve "$dir/$f") ;;
        *) continue ;;
      esac
      [ -f "$rm_path" ] || continue
      verify_model "$rm_path" "$sha"
      printf '%s' "$rm_path"
      rm -f "$rm_rows"
      return 0
    done < "$rm_rows"
  done
  # Background download (start.sh MODELS_BG=1 sets MODELS_PENDING_OK=1): a role other than
  # general whose file is still downloading is served from its final path. The router only
  # opens a model file when it loads it, so the role hot-adds once the download lands
  # (watched below). The general role must exist: chat starts with it.
  if [ "${MODELS_PENDING_OK:-0}" = 1 ] && [ "$1" != general ]; then
    while IFS=$tab read -r f sha dir; do
      case "$dir" in -) rm_path=$(gguf_resolve "models/$1/$f") ;; models/*) rm_path=$(gguf_resolve "$dir/$f") ;; *) continue ;; esac
      mkdir -p "$ROOT/.cache"
      printf '%s\t%s\t%s\n' "$1" "$rm_path" "$sha" >> "$ROOT/.cache/pending-models"
      echo "serve.sh: the $1 role's model $(basename "$rm_path") is still downloading; it hot-adds when done" >&2
      printf '%s' "$rm_path"
      rm -f "$rm_rows"
      return 0
    done < "$rm_rows"
  fi
  rm -f "$rm_rows"
  if [ -n "${MODELS_DIR:-}" ]; then
    die "no model for the $1 role in $MODELS_DIR/$1/"
  fi
  die "no model for the $1 role in $(gguf_home)/models/$1/ or $ROOT/models/$1/"
}
rm -f "$ROOT/.cache/pending-models" "$ROOT"/.cache/hotadded.*
is_pending() { [ -f "$ROOT/.cache/pending-models" ] && cut -f2 "$ROOT/.cache/pending-models" | grep -qxF "$1"; }
M_GENERAL=$(role_model general)
M_CODER=$(role_model coder)
M_DECISION=$(role_model decision)
if is_pending "$M_DECISION"; then   # loaded on startup only once its download lands (hot-add watcher)
  OVERLAY=$(printf '%s' "${OVERLAY:-}" | sed 's/decision\.load-on-startup=true//g'); DECISION_LOAD_LATER=$RESIDENT; RESIDENT=0
fi
# embed_model: like role_model but returns empty (no die) when no file exists.
# The embed server is optional — only started when a model is on disk.
embed_model() {
  em_rows=$(mktemp)
  manifest_rows "role=embed" > "$em_rows"
  ef=$(section_value embed model)
  if [ -n "$ef" ]; then
    if [ -f "$ef" ]; then
      check_model "$ef" "[embed] model"
      printf '%s' "$ef"
    else
      warn "[embed] model = $ef: file not found; embedding server will not start"
    fi
    rm -f "$em_rows"
    return 0
  fi
  em_path=""; em_set=0
  em_path=$(model_set_path embed) && em_set=1 || [ $? = 1 ] || exit 1
  if [ "$em_set" = 1 ]; then printf '%s' "$em_path"; rm -f "$em_rows"; return 0; fi
  while IFS=$tab read -r ef esha edir; do
    [ "$edir" = "-" ] || continue
    em_path=$(gguf_resolve "models/embed/$ef")
    [ -f "$em_path" ] || continue
    verify_model "$em_path" "$esha"
    printf '%s' "$em_path"
    rm -f "$em_rows"
    return 0
  done < "$em_rows"
  rm -f "$em_rows"
  return 0
}
M_EMBED=$(embed_model)
for r in general coder decision; do
  case "$r" in
    general) m=$M_GENERAL ;;
    coder) m=$M_CODER ;;
    *) m=$M_DECISION ;;
  esac
  for g in "$(dirname "$m")"/*.gguf; do
    [ -f "$g" ] && [ "$g" != "$m" ] && echo "serve.sh: note: $g is ignored (the $r role serves $(basename "$m"))" >&2
  done
done

locale_model() {
  lm=$(section_value "locale.$LANG_CODE.$1" model)
  if [ -n "$lm" ] && [ -f "$lm" ]; then printf '%s' "$lm"; fi
  return 0
}
LANG_MODEL=""
SWAP_ROLES=""
if [ "$LANG_CODE" = en ] || [ "$MODE" = off ]; then MODE=off
else
  case "$MODE" in
    swap)
      [ -n "$(locale_model general)" ] || die "LANGUAGE_MODE=swap: no installed model for [locale.$LANG_CODE.general]"
      SWAP_ROLES=general
      check_model "$(locale_model general)" "[locale.$LANG_CODE.general] model"
      if [ "$SWAP_CODER" = 1 ]; then
        if [ -n "$(locale_model coder)" ]; then
          SWAP_ROLES="general coder"
          check_model "$(locale_model coder)" "[locale.$LANG_CODE.coder] model"
          warn "SWAP_CODER=1: the coder role now uses the locale model; it must emit tool calls"
        else warn "SWAP_CODER=1 but no installed [locale.$LANG_CODE.coder] model; coder unchanged"; fi
      fi
      ;;
    interpret)
      lm_rows=$(mktemp)
      manifest_rows "role=language" > "$lm_rows"
      while IFS=$tab read -r f sha _; do
        if [ -n "${LANGUAGE_DIR:-}" ]; then lm_path=$LANGUAGE_DIR/$f
        else lm_path=$(gguf_resolve "models-optional/language/$f"); fi
        [ -f "$lm_path" ] || continue
        verify_model "$lm_path" "$sha"
        LANG_MODEL=$lm_path
        break
      done < "$lm_rows"
      rm -f "$lm_rows"
      if [ -z "$LANG_MODEL" ]; then
        if [ -n "${LANGUAGE_DIR:-}" ]; then
          die "LANGUAGE_MODE=interpret: no interpreter model in $LANGUAGE_DIR"
        fi
        die "LANGUAGE_MODE=interpret: no interpreter model in $(gguf_home)/models-optional/language or $ROOT/models-optional/language"
      fi
      ;;
  esac
fi

T_GENERAL=$(chat_template_for "$( case " $SWAP_ROLES " in *" general "*) locale_model general ;; *) printf '%s' "$M_GENERAL" ;; esac )")
T_CODER=$(chat_template_for "$( case " $SWAP_ROLES " in *" coder "*) locale_model coder ;; *) printf '%s' "$M_CODER" ;; esac )")
T_DECISION=$(chat_template_for "$M_DECISION")
T_LANGUAGE=""
[ -n "$LANG_MODEL" ] && T_LANGUAGE=$(chat_template_for "$LANG_MODEL")
# >>> ctx-fit (tests/test_ctx_fit.sh runs this block)
# Fit each role's context to its model's real limit (issue: ctx vs n_ctx_train). The manifest
# records n_ctx_train per file (read from the GGUF header at the pinned revision). A profile
# ctx-size above it is lowered to it (llama-server would cap the slot anyway, with a warning);
# batch / ubatch / kv-unified-per-slot never exceed the fitted ctx. No RoPE/YaRN stretching
# here: going past n_ctx_train stays an explicit opt-in (rope-scaling keys in the preset).
CTX_FIT=""
preset_raw() { # SECTION KEY: the raw value in $MODELS_PRESET, else empty
  awk -v want="$1" -v key="$2" '/^\[/ { sec = substr($0, 2, index($0, "]") - 2); next }
    sec == want && $0 ~ ("^" key "[ \t]*=") { sub(/^[^=]*=[ \t]*/, ""); sub(/[ \t\r]+$/, ""); print; exit }' "$MODELS_PRESET"
}
ov_get() { for og_x in $OVERLAY; do [ "${og_x%%=*}" = "$1" ] && og_v=${og_x#*=}; done; printf '%s' "${og_v:-}"; og_v=""; }
role_value() { # ROLE KEY: overlay, then [ROLE], then [*]
  rv=$(ov_get "$1.$2"); [ -n "$rv" ] || rv=$(preset_raw "$1" "$2")
  [ -n "$rv" ] || rv=$(ov_get "*.$2"); [ -n "$rv" ] || rv=$(preset_raw '*' "$2"); printf '%s' "$rv"
}
n_ctx_train_of() {
  awk -v match_kv="" -v fields="file n_ctx_train" -f "$ROOT/scripts/lib/manifest.awk" "$MANIFEST" |
    awk -F '\t' -v f="$(basename "$1")" '$1 == f && $2 ~ /^[0-9]+$/ { print $2; exit }'
}
for fit_pair in "general:$M_GENERAL" "coder:$M_CODER" "decision:$M_DECISION" "language:$LANG_MODEL"; do
  fit_role=${fit_pair%%:*}; fit_model=${fit_pair#*:}
  [ -n "$fit_model" ] || continue
  fit_train=$(n_ctx_train_of "$fit_model"); [ -n "$fit_train" ] || continue
  fit_ctx=$(role_value "$fit_role" ctx-size)
  case "$fit_ctx" in ''|*[!0-9]*) continue ;; esac
  [ -n "$(role_value "$fit_role" rope-scaling)$(role_value "$fit_role" rope-scale)$(role_value "$fit_role" yarn-orig-ctx)" ] && continue
  fit_eff=$fit_ctx
  if [ "$fit_ctx" -gt "$fit_train" ]; then
    fit_eff=$fit_train; ov_set "$fit_role.ctx-size" "$fit_eff"
    CTX_FIT="$CTX_FIT $fit_role=$fit_eff(model max; profile asked $fit_ctx)"
    echo "serve.sh: context $fit_role $fit_eff (model max; profile asked $fit_ctx)" >&2
  fi
  for fit_k in batch-size ubatch-size kv-unified-per-slot; do
    fit_v=$(role_value "$fit_role" "$fit_k")
    case "$fit_v" in ''|*[!0-9]*) continue ;; esac
    [ "$fit_v" -gt "$fit_eff" ] && ov_set "$fit_role.$fit_k" "$fit_eff"
  done
done
# <<< ctx-fit
mkdir -p "$ROOT/.cache"
EFFECTIVE_PRESET=$ROOT/.cache/models-preset.effective.ini
echo "$SIZING" > "$ROOT/.cache/sizing"   # shown by the cockpit
LOC_GENERAL=$(section_value "locale.$LANG_CODE.general" model)
LOC_CODER=$(section_value "locale.$LANG_CODE.coder" model)
awk -v overlay="$OVERLAY" -v lang="$LANG_CODE" -v swap="$SWAP_ROLES" -v root="$ROOT" \
    -v loc_general="$LOC_GENERAL" -v loc_coder="$LOC_CODER" \
    -v m_general="$M_GENERAL" -v m_coder="$M_CODER" -v m_decision="$M_DECISION" -v m_language="$LANG_MODEL" -v m_embed="$M_EMBED" \
    -v t_general="$T_GENERAL" -v t_coder="$T_CODER" -v t_decision="$T_DECISION" -v t_language="$T_LANGUAGE" '
  function secname(line) { return substr(line, 2, index(line, "]") - 2) }
  function keyof(line,   k) { k = line; sub(/[ \t]*=.*/, "", k); return k }
  function valof(line,   v) { v = line; sub(/^[^=]*=[ \t]*/, "", v); return v }
  BEGIN { n = split(overlay, o, " "); for (i = 1; i <= n; i++) { split(o[i], kv, "="); ov[kv[1]] = kv[2]; ord[i] = kv[1] }
          ns = split(swap, sw, " "); for (i = 1; i <= ns; i++) swapped[sw[i]] = 1
          rm["general"] = m_general; rm["coder"] = m_coder; rm["decision"] = m_decision
          if (m_language != "") rm["language"] = m_language
          if (m_embed != "") rm["embed"] = m_embed
          if (t_general != "") tf["general"] = t_general; if (t_coder != "") tf["coder"] = t_coder
          if (t_decision != "") tf["decision"] = t_decision; if (t_language != "") tf["language"] = t_language }
  FNR == NR { if ($0 ~ /^\[/) { s = secname($0); split(s, p, "."); cur = (p[1] == "locale" && p[2] == lang && (p[3] in swapped)) ? p[3] : "" ; next }
              if (cur != "" && $0 ~ /^[A-Za-z0-9_-]+[ \t]*=/) { k = keyof($0); v = valof($0)
                if (k == "reasoning" && ((cur ".reasoning") in ov)) next
                if (k == "model" && v !~ /^\//) {
                  if (cur == "general" && loc_general != "") v = loc_general
                  else if (cur == "coder" && loc_coder != "") v = loc_coder
                  else v = root "/" v
                }
                lk[cur "." k] = v; lord[cur, ++lc[cur]] = k }
              next }
  function flush(   i, k) {
    if (sec == "" || skip) return
    for (i = 1; i <= lc[sec]; i++) { k = lord[sec, i]; if (!((sec "." k) in seen)) print k " = " lk[sec "." k] }
    for (i = 1; i <= n; i++) { k = ord[i]; if (index(k, sec ".") == 1 && !(k in seen)) print substr(k, length(sec) + 2) " = " ov[k] }
    if ((sec in rm) && !((sec ".model") in seen) && !((sec ".model") in lk)) print "model = " rm[sec]
    if ((sec in tf) && !((sec ".chat-template-file") in seen)) print "chat-template-file = " tf[sec]
    if (sec == "general" && !((sec ".alias") in seen) && !((sec ".alias") in lk)) print "alias = chat"
    if (sec == "decision" && !((sec ".alias") in seen) && !((sec ".alias") in lk)) print "alias = route"
    if (sec == "language" && !((sec ".alias") in seen) && !((sec ".alias") in lk)) print "alias = translate"
    if (sec == "embed" && !((sec ".alias") in seen) && !((sec ".alias") in lk)) print "alias = embed"
  }
  /^\[.*\]/ { flush(); sec = secname($0); had[sec] = 1; skip = (sec ~ /^locale\./) || (sec == "language" && m_language == ""); if (!skip) print; next }
  skip { next }
  /^[A-Za-z0-9_-]+[ \t]*=/ { k = keyof($0); key = sec "." k
    if (key in lk) { print k " = " lk[key]; seen[key] = 1; next }
    if (key in ov) { print k " = " ov[key]; seen[key] = 1; next }
    if (k == "model" && (sec in rm)) { print "model = " rm[sec]; seen[key] = 1; next }
    if (k ~ /^(model|mmproj)$|-(file|config|dir|path)$/) { v = valof($0); if (v != "" && v !~ /^\//) { print k " = " root "/" v; next } } }
  { print }
  END { flush(); split("general coder decision language embed", rr, " ")
        for (i = 1; i <= 5; i++) if ((rr[i] in rm) && !(rr[i] in had)) {
          print ""; print "[" rr[i] "]"; print "model = " rm[rr[i]]
          if (rr[i] in tf) print "chat-template-file = " tf[rr[i]]
          if (rr[i] == "general") print "alias = chat"
          if (rr[i] == "decision") print "alias = route"
          if (rr[i] == "language") print "alias = translate"
          if (rr[i] == "embed") print "alias = embed"
        } }
' "$MODELS_PRESET" "$MODELS_PRESET" > "$EFFECTIVE_PRESET"
# LFM3 family multimodal picks (cbl #49): each installed role=media row (model + mmproj, from
# fetch-models.sh --pick lfm3-vl|lfm3-omni|lfm3-audio) is served as model alias <pick> with
# --mmproj, plus the row's ctx/reasoning/n_predict. MEDIA_MODELS=0 turns this off. Nothing is served when none is installed.
if [ "${MEDIA_MODELS:-1}" != 0 ]; then
  md_rows=$(mktemp)
  awk -v match_kv="role=media" -v fields="pick file sha256 dir mmproj mmproj_sha256 ctx reasoning n_predict" -f "$ROOT/scripts/lib/manifest.awk" "$MANIFEST" > "$md_rows"
  while IFS=$tab read -r md_pick md_file md_sha md_dir md_mp md_mpsha md_ctx md_rea md_np; do
    case "$md_mp" in ""|-) continue ;; esac
    [ "$md_dir" = "-" ] && md_dir="models-optional/$md_pick"
    md_path=$(gguf_resolve "$md_dir/$md_file")
    md_mpath="$(dirname "$md_path")/$md_mp"
    [ -f "$md_path" ] || continue
    if [ ! -f "$md_mpath" ]; then warn "$md_pick: $md_mp missing; run scripts/fetch-models.sh --pick $md_pick"; continue; fi
    verify_model "$md_path" "$md_sha"
    verify_model "$md_mpath" "$md_mpsha"
    printf '\n[%s]\nmodel = %s\nmmproj = %s\nalias = %s\n' "$md_pick" "$md_path" "$md_mpath" "$md_pick" >> "$EFFECTIVE_PRESET"
    # Per-pick params from the manifest (LFM3 audio: small media ctx, reasoning off, larger n-predict).
    case "$md_ctx" in ""|-) ;; *) printf 'ctx-size = %s\n' "$md_ctx" >> "$EFFECTIVE_PRESET" ;; esac
    case "$md_rea" in ""|-) ;; *) printf 'reasoning = %s\n' "$md_rea" >> "$EFFECTIVE_PRESET" ;; esac
    case "$md_np" in ""|-) ;; *) printf 'n-predict = %s\n' "$md_np" >> "$EFFECTIVE_PRESET" ;; esac
    echo "serve.sh: serving $md_pick ($md_file + --mmproj $md_mp)" >&2
  done < "$md_rows"
  rm -f "$md_rows"
fi
printf '{"locale": "%s", "mode": "%s", "swapped": "%s"}\n' "$LANG_CODE" "$MODE" "$SWAP_ROLES" > "$ROOT/.cache/language.json"

is_loopback_list "$HOST" || warn "$(t "the chosen host '$HOST' is not loopback; keep the API key secret")"

# One stable key per instance (docs/api-key-design.md): load it; create it atomically ONLY
# when missing (adopting a legacy .secrets/api-keys); never rotate it on startup.
instance_key_ensure "$API_KEY_FILE" "$ROOT/.secrets/api-keys"
API_KEYS=$(grep -v -e '^#' -e '^[[:space:]]*$' "$API_KEY_FILE" | tr -d ' \r' | tr '\n' ',' | sed 's/,$//')
[ -n "$API_KEYS" ] || die "no key in $API_KEY_FILE"

if [ -n "$MCP_CONFIG" ] && [ "$MCP_CONFIG" = "$ROOT/config/mcp-servers.json" ] && ! command -v python3 >/dev/null 2>&1; then
  warn "$(t "python3 is missing; the bundled example MCP server will not run, but MCP stays active for any other configured servers")"
fi

mkdir -p "$WORKDIR"
WORKDIR=$(cd "$WORKDIR" && pwd)
CONTAINER_ID=""
ENGINE=""
je() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
start_container() {
  ENGINE=$1
  userns=""
  if [ "$1" = podman ]; then
    rootless=$("$1" info --format '{{.Host.Security.Rootless}}' 2>/dev/null || true)
    case "$rootless" in true|True) userns=--userns=keep-id ;; esac
  fi
  if [ -n "$userns" ]; then
    CONTAINER_ID=$("$ENGINE" run -d --rm "$userns" -v "$WORKDIR:/work" -w /work "$TOOLS_IMAGE" sleep infinity) || return 1
  else
    CONTAINER_ID=$("$ENGINE" run -d --rm -v "$WORKDIR:/work" -w /work "$TOOLS_IMAGE" sleep infinity) || return 1
  fi
  RUNTIME_ARG=$ENGINE-container:$CONTAINER_ID
  TOOL_CWD=/work
  sc_err=$(mktemp)
  if ! ( cd / && "$ENGINE" exec -w /work "$CONTAINER_ID" sh -c 'test -d / && test -d /work && test "$(pwd)" = /work' ) 2>"$sc_err"; then
    echo "serve.sh: $(t "the tools container could not be started")" >&2
    echo "serve.sh: /work is $WORKDIR" >&2
    cat "$sc_err" >&2
    "$ENGINE" exec -w / "$CONTAINER_ID" pwd >&2 || true
    rm -f "$sc_err"
    return 1
  fi
  rm -f "$sc_err"
  echo "serve.sh: /work is $WORKDIR" >&2
}
cleanup() {
  if [ -n "${RECOVER_PID:-}" ]; then kill "$RECOVER_PID" 2>/dev/null || true; fi
  if [ -n "${METRICS_PID:-}" ]; then kill "$METRICS_PID" 2>/dev/null || true; fi
  if [ -n "$CONTAINER_ID" ]; then "$ENGINE" rm -f "$CONTAINER_ID" >/dev/null 2>&1 || true; fi
  # router and embed run in their own process groups (setsid): stop them with serve.sh, whatever
  # ended serve.sh, so no llama-server is left holding the port (a restart would move to another
  # port and so another instance key). TERM, then KILL what is still there after 10 s.
  for cp in ${SERVER_PID:-} ${EMBED_PID:-}; do
    kill -TERM "-$cp" 2>/dev/null || kill -TERM "$cp" 2>/dev/null || true
  done
  for cp in ${SERVER_PID:-} ${EMBED_PID:-}; do
    ci=0; while [ "$ci" -lt 20 ] && kill -0 "$cp" 2>/dev/null; do sleep 0.5; ci=$((ci + 1)); done
    if kill -0 "$cp" 2>/dev/null; then kill -KILL "-$cp" 2>/dev/null || kill -KILL "$cp" 2>/dev/null || true; fi
  done
  if [ -n "${SERVER_PID:-}" ] && [ -f "$ROOT/.cache/serve.ready" ] && [ "$(cut -d' ' -f2 "$ROOT/.cache/serve.ready" 2>/dev/null)" = "$SERVER_PID" ]; then
    rm -f "$ROOT/.cache/serve.ready"
  fi
  if [ -n "${LLAMA_CACHE_DIR:-}" ]; then rm -rf "$LLAMA_CACHE_DIR"; fi
  if [ "${TERMUX_WAKE_LOCKED:-0}" = 1 ] && command -v termux-wake-unlock >/dev/null 2>&1; then
    termux-wake-unlock >/dev/null 2>&1 || true
  fi
  rm -rf "$ua_dir"
  if [ -n "${KEY_SED_FILE:-}" ]; then rm -f "$KEY_SED_FILE"; KEY_SED_FILE=""; fi
}
# issue #35: a foreground start.sh hands serve.sh its background download; stop it
# when serve.sh really exits (retry_server re-execs with cleanup only, so it survives).
serve_exit() {
  cleanup
  if [ -n "${FAMILIA_BG_FETCH_PID:-}" ]; then
    . "$ROOT/scripts/lib/bgfetch.sh"
    bgfetch_stop "$FAMILIA_BG_FETCH_PID"
  fi
}
trap serve_exit EXIT
# start.sh takes this lock and then execs serve.sh. A direct serve.sh must
# take it too, or Android freezes the server once Termux is in the background.
if [ "$IS_ANDROID" = 1 ] && [ "${TERMUX_WAKE_LOCKED:-0}" != 1 ] \
  && command -v termux-wake-lock >/dev/null 2>&1; then
  termux-wake-lock >/dev/null 2>&1 && TERMUX_WAKE_LOCKED=1 || true
fi

RUNTIME_ARG=""
TOOL_CWD=$WORKDIR
case "$TOOLS_RUNTIME" in
  auto)
    if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
      start_container podman || die "$(t "the tools container could not be started")"
    elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
      start_container docker || die "$(t "the tools container could not be started")"
    else
      echo "serve.sh: $(t "no container engine found, so tools run on this computer as your user")" >&2
      echo "serve.sh: $(t "They start in the project directory but can reach other files you can read.")" >&2
      echo "serve.sh: $(t "lean tools are fewer; an empty TOOLS list turns them off; a container keeps them inside it")" >&2
    fi
    ;;
  host) warn "TOOLS_RUNTIME=host: tools run on the host with this user's permissions" ;;
  podman:*|docker:*)
    TOOLS_IMAGE=${TOOLS_RUNTIME#*:}
    start_container "${TOOLS_RUNTIME%%:*}" || die "$(t "the tools container could not be started")"
    ;;
  *) RUNTIME_ARG=$TOOLS_RUNTIME; TOOL_CWD="" ;;
esac
if [ -n "$CONTAINER_ID" ]; then
  printf '{"runtime":"%s","cwd":"/work","mount":"%s"}\n' "$(je "$RUNTIME_ARG")" "$(je "$WORKDIR")" > "$ROOT/.cache/tools.json"
elif [ -n "$RUNTIME_ARG" ]; then
  printf '{"runtime":"%s","cwd":"","mount":""}\n' "$(je "$RUNTIME_ARG")" > "$ROOT/.cache/tools.json"
else
  printf '{"runtime":"host","cwd":"%s","mount":""}\n' "$(je "$WORKDIR")" > "$ROOT/.cache/tools.json"
fi

env_dump=$(mktemp)
printenv > "$env_dump" || true
while IFS= read -r ev; do
  ev_name=${ev%%=*}
  case "$ev_name" in
    LLAMA_ARG_*|LLAMA_API_KEY|LLAMA_APP_CMD|LLAMA_SERVER_ROUTER_PORT|LLAMA_SERVER_CHILD_MODE|\
    LLAMA_SERVER_SLOTS_DEBUG|LLAMA_SERVER_SLOTS_N_DIFF|LLAMA_MEDIA_MARKER|LLAMA_TRACE|LLAMA_CACHE|HF_ENDPOINT|MODEL_ENDPOINT)
      unset "$ev_name" || true
      ;;
  esac
done < "$env_dump"
rm -f "$env_dump"
export LLAMA_API_KEY="$API_KEYS"
# The pinned fork tags every log line with [pid] (children: [pid model:port]); LLAMA_LOG_PID=0 turns it off.
export LLAMA_LOG_PID="${LLAMA_LOG_PID:-1}"
for d in "$ROOT"/.cache/llama-cache "$ROOT"/.cache/llama-cache.*; do
  [ -e "$d" ] || [ -h "$d" ] || continue
  owner=${d#"$ROOT"/.cache/llama-cache.}
  owner=${owner%%.*}
  case "$owner" in
    ''|*[!0-9]*) rm -rf "$d" ;;
    *)
      if [ "$d" = "$ROOT/.cache/llama-cache" ] || ! kill -0 "$owner" 2>/dev/null; then rm -rf "$d"; fi
      ;;
  esac
done
LLAMA_CACHE_DIR=$(mktemp -d "$ROOT/.cache/llama-cache.$$.XXXXXX") || die "cannot create a cache directory"
export LLAMA_CACHE="$LLAMA_CACHE_DIR"
export LLAMA_ARG_OFFLINE=1
export MODEL_ENDPOINT="https://offline.invalid/"
# Older llama-server builds may pass router tool settings to child instances.
# Keep tools enabled for baseline compatibility, but warn when child isolation is unavailable.
if [ -n "$TOOLS" ] || [ -n "$MCP_CONFIG" ] || [ -n "$RUNTIME_ARG" ]; then
  if ! grep -aqs "router-child-no-tools" "$BIN" "$(dirname "$BIN")"/libllama-server* "$(dirname "$BIN")"/*.so* 2>/dev/null; then
    warn "$BIN lacks router-child-no-tools support: child instances may inherit tool and MCP settings"
    # ROUTER_TOOLS_OFF=1; TOOLS_SET="off (unpatched llama-server)"
  fi
fi
if [ "${ROUTER_TOOLS_OFF:-0}" != 1 ]; then
  [ -n "$TOOLS" ] && export LLAMA_ARG_TOOLS="$TOOLS"
  [ -n "$RUNTIME_ARG" ] && export LLAMA_ARG_TOOLS_RUNTIME="$RUNTIME_ARG"
fi
if [ -n "$MCP_CONFIG" ] && [ "${ROUTER_TOOLS_OFF:-0}" != 1 ]; then
  # Base config + enabled starter picks (config/mcp-servers.starter.json, MCP_PICKS=a,b).
  if command -v python3 >/dev/null 2>&1; then
    python3 "$ROOT/scripts/lib/mcp_load.py" --root "$ROOT" --base "$(abspath "$MCP_CONFIG")" \
      --starter "$(abspath "$MCP_STARTER")" --picks "$MCP_PICKS" \
      --out "$ROOT/.cache/mcp-servers.effective.json" || die "MCP config could not be built"
  else
    [ -z "$MCP_PICKS" ] || warn "python3 is missing: MCP_PICKS ($MCP_PICKS) ignored"
    root_json=$(printf '%s' "$ROOT" | sed -e 's/[\\"]/\\&/g')
    sed "s|@ROOT@|$root_json|g" "$(abspath "$MCP_CONFIG")" > "$ROOT/.cache/mcp-servers.effective.json"
  fi
  export LLAMA_ARG_MCP_SERVERS_CONFIG="$ROOT/.cache/mcp-servers.effective.json"
fi

# Metrics / telemetry gate (config/metrics.json, default ON). The turbo button (--turbo,
# FAMILIA_TURBO=1, or turbo_button.turbo:true) turns ALL collection off: no /metrics endpoint,
# no sampler. Without python3 the gate cannot be read, so nothing is collected.
METRICS_ON=0
if command -v python3 >/dev/null 2>&1; then
  if METRICS_STATE=$(FAMILIA_TURBO=${FAMILIA_TURBO:-} python3 "$ROOT/scripts/lib/metrics.py" status); then METRICS_ON=1; fi
else
  METRICS_STATE="off (python3 missing)"
fi
echo "serve.sh: metrics $METRICS_STATE" >&2
[ "$METRICS_ON" = 1 ] && export LLAMA_ARG_ENDPOINT_METRICS=1

LISTEN_HOST=$(bind_hosts "$HOST")
PROBE_HOST=$(probe_host_of "$HOST")
PROBE_URL_HOST=$(url_host "$PROBE_HOST")
SLOT_DIR=$ROOT/.cache/slot-dumps
mkdir -p "$SLOT_DIR"
chmod 700 "$SLOT_DIR" 2>/dev/null || true
engine_tag=$("$BIN" --version 2>/dev/null | head -n 1) || engine_tag="unknown"
if [ -f "$SLOT_DIR/engine-tag.txt" ]; then
  if [ "$(cat "$SLOT_DIR/engine-tag.txt")" != "$engine_tag" ]; then
    echo "serve.sh: engine changed; discarding incompatible slot snapshots" >&2
    rm -f "$SLOT_DIR"/* 2>/dev/null || true
  fi
fi
echo "$engine_tag" > "$SLOT_DIR/engine-tag.txt"
set -- \
  --host "$LISTEN_HOST" --port "$PORT" \
  --models-preset "$EFFECTIVE_PRESET" \
  --models-max "$ROUTER_MAX" \
  --slot-save-path "$SLOT_DIR/" \
  --threads "$THREADS" --threads-batch "$THREADS_BATCH" \
  --n-gpu-layers "$GPU_LAYERS" --fit on
[ -n "$LOAD_MODE" ] && set -- "$@" --load-mode "$LOAD_MODE"
[ "$REPACK" = off ] && set -- "$@" --no-repack
LOG_FILE=$(abspath "$LOG_FILE")
echo "serve.sh: logs: router $LOG_FILE" >&2
set -- "$@" --log-file "$LOG_FILE"
j=1
while [ "$j" -le "$ua_n" ]; do
  set -- "$@" "$(cat "$ua_dir/$j")"
  j=$((j + 1))
done

# Vulkan builds allocate large Vulkan host buffers in shared memory even with -ngl 0
# (miryam, b11374: ~1.83 GB shmem, counted against a memory-cap scope, stalled the server).
# With no GPU layers, hide the Vulkan devices so the build runs truly CPU-only. An explicit
# GGML_VK_VISIBLE_DEVICES (even empty) from the user is respected.
eff_ngl=$GPU_LAYERS; prev=""
for a in "$@"; do
  case "$prev" in -ngl|--n-gpu-layers|--gpu-layers) eff_ngl=$a ;; esac
  case "$a" in --n-gpu-layers=*|--gpu-layers=*) eff_ngl=${a#*=} ;; esac
  prev=$a
done
if [ "$eff_ngl" = 0 ] && [ -z "${GGML_VK_VISIBLE_DEVICES+set}" ]; then
  export GGML_VK_VISIBLE_DEVICES=
  echo "serve.sh: gpu-layers 0: GGML_VK_VISIBLE_DEVICES= (Vulkan off, no host-buffer bloat)" >&2
fi
echo "serve.sh: $BIN $*" >&2
echo "serve.sh: env LLAMA_API_KEY=<from $API_KEY_FILE> LLAMA_ARG_TOOLS=${LLAMA_ARG_TOOLS:-} LLAMA_ARG_TOOLS_RUNTIME=${LLAMA_ARG_TOOLS_RUNTIME:-}" >&2
resident_note=""
[ "$RESIDENT" = 1 ] && resident_note=" + decision kept loaded"
{
  printf '  Sizing:  %s (SIZING=monolithic|distributed, per host in .cache/panel.env)\n' "$SIZING"
  printf '  Profile: %s (%s): %s general/coder model(s) loaded%s%s\n' \
    "$PROFILE" "$PROFILE_WHY" "$MODELS_MAX" "$resident_note" "${TUNED:+; set:$TUNED}"
  [ -n "$CTX_FIT" ] && printf '  Context: fitted to model limits:%s\n' "$CTX_FIT"
  echo '  Change:  PROFILE=lowram|moderate|default, or --ctx-size/--coder-ctx/--general-ctx, CTX_SIZE CODER_CTX GENERAL_CTX MODELS_MAX PARALLEL THREADS TOOLS (README "Light tuning")'
} > "$ROOT/.cache/profile.txt"
echo "serve.sh: model set: $MODEL_SET (MODEL_SET / --set official|unimpeded; config/model-sets.json)" >&2
echo "serve.sh: sizing=$SIZING profile=$PROFILE ($PROFILE_WHY; RAM ${MEM_MB} MB, ${AVAIL_MB} MB free, android=$IS_ANDROID) models-max=$ROUTER_MAX tools=$TOOLS_SET threads=$THREADS ($THREADS_SRC) threads-batch=$THREADS_BATCH gpu-layers=$GPU_LAYERS repack=$REPACK load-mode=$LOAD_MODE" >&2
echo "serve.sh: models: general=$M_GENERAL coder=$M_CODER decision=$M_DECISION" >&2
echo "serve.sh: language: locale=$LANG_CODE ($LOCALE_SRC) mode=$MODE${SWAP_ROLES:+ swapped=[$SWAP_ROLES]}${LANG_MODEL:+ language-slot=$LANG_MODEL}" >&2
echo "serve.sh: tools cwd for clients (x-tool-cwd): ${TOOL_CWD:-<runtime default>}" >&2
want_gpu=$(gpu_variant)
case "$BIN" in
  *-cpu/*|*-cpu/llama-server)
    if [ "$want_gpu" != cpu ]; then
      warn "$(t "this binary is CPU-only and a GPU is present; set VARIANT and start again")"
    fi
    ;;
esac

if [ -n "$CONTAINER_ID" ]; then SERVER_CWD=/; else SERVER_CWD=$WORKDIR; fi
SERVE_PID=$$
READY_FILE=$ROOT/.cache/serve.ready
rm -f "$READY_FILE" "$LOG_FILE"
( umask 077; : > "$LOG_FILE" ) 2>/dev/null || true
if command -v setsid >/dev/null 2>&1; then
  ( cd "$SERVER_CWD" && exec setsid "$BIN" "$@" ) &
else
  ( cd "$SERVER_CWD" && exec "$BIN" "$@" ) &
fi
SERVER_PID=$!
EMBED_PID=""
if [ -n "$M_EMBED" ]; then
  # [embed] keys become flags (pooling, ctx-size, batch/ubatch: REQUIRED, familia #51)
  EMBED_ARGS=$(awk '/^\[/ { sec = substr($0, 2, index($0, "]") - 2); next }
      sec == "embed" && /^[A-Za-z0-9_-]+[ \t]*=/ { k = $0; sub(/[ \t]*=.*/, "", k); v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t\r]+$/, "", v)
        if (k != "model" && k != "alias") printf "--%s %s ", k, v }' "$MODELS_PRESET")
  case " $EMBED_ARGS " in *" --pooling "*) ;; *) die "[embed] has no pooling key: an embedder needs --pooling (REQUIRED by its card, familia #51)" ;; esac
  actual_embed_port=${EMBED_PORT:-$((PORT+1))}
  embed_log="$ROOT/.cache/embed.log"
  rm -f "$embed_log"
  echo "serve.sh: starting embed server on port $actual_embed_port with $M_EMBED" >&2
  if command -v setsid >/dev/null 2>&1; then
    ( cd "$SERVER_CWD" && exec setsid "$BIN" --host "$LISTEN_HOST" --port "$actual_embed_port" --model "$M_EMBED" --embeddings $EMBED_ARGS --log-file "$embed_log" ) &
  else
    ( cd "$SERVER_CWD" && exec "$BIN" --host "$LISTEN_HOST" --port "$actual_embed_port" --model "$M_EMBED" --embeddings $EMBED_ARGS --log-file "$embed_log" ) &
  fi
  EMBED_PID=$!
fi
RECOVER_PID=""

if command -v python3 >/dev/null 2>&1; then
  RECOVER_URL="http://$PROBE_URL_HOST:$PORT" API_KEY_FILE="$API_KEY_FILE" \
    python3 "$ROOT/scripts/recover.py" >>"$ROOT/.cache/recover.log" 2>&1 &
  RECOVER_PID=$!
fi
METRICS_PID=""
if [ "$METRICS_ON" = 1 ]; then
  python3 "$ROOT/scripts/lib/metrics.py" sample --url "http://$PROBE_URL_HOST:$PORT" \
    --key-file "$API_KEY_FILE" --engine "$engine_tag" >/dev/null 2>&1 &
  METRICS_PID=$!
fi

said_listening() {
  [ -f "$LOG_FILE" ] && grep -F "listening on http://" "$LOG_FILE" 2>/dev/null | grep -E ":$PORT([^0-9]|\$)" >/dev/null
}
listener_is_ours() {
  [ "$IS_ANDROID" = 1 ] && return 2
  if command -v ss >/dev/null 2>&1; then
    ss -ltnpH "sport = :$PORT" 2>/dev/null | grep -q "pid=$SERVER_PID," && return 0
    if [ -n "$(ss -ltnH "sport = :$PORT" 2>/dev/null)" ] && ss -ltnpH 2>/dev/null | grep -q 'pid='; then return 1; fi
  fi
  if command -v lsof >/dev/null 2>&1; then
    lsof -a -p "$SERVER_PID" -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1 && return 0
    return 1
  fi
  return 2
}
# Readiness ceiling (seconds): the router must say "listening" and answer /health. A first
# start loads (and may hash) models: slow on a phone, a 2-core or throttled CPU. READY_TIMEOUT
# overrides (0 = wait as long as the server lives). Progress every READY_EVERY seconds.
case "${READY_TIMEOUT:-auto}" in
  auto)
    READY_TIMEOUT=1800
    if [ "$IS_ANDROID" = 1 ] || [ "$PROFILE" = lowram ] || [ "$(logical_cpus 2>/dev/null || echo 4)" -le 2 ]; then READY_TIMEOUT=3600; fi ;;
  *[!0-9]*|"") die "READY_TIMEOUT must be seconds (0 = no limit)" ;;
esac
READY_EVERY=${READY_EVERY:-30}
STUCK_FILE=$ROOT/.cache/serve.stuck
rm -f "$STUCK_FILE"
# STARTUP_LOG=live (default) streams every llama-server line to this terminal while it starts
# (the cockpit streams the same file); quiet = progress lines only.
LIVE_TAIL_PID=""
# issue #38: mask instance keys in everything streamed to the start log/terminal.
# The sed script lives in a 0600 temp file (umask 077, mktemp, no clobber) so the
# keys never appear in the live-tail process argv (sed -u -e "$KEY_SED" would).
KEY_SED_FILE=""
if [ "${STARTUP_LOG:-live}" = live ] && command -v tail >/dev/null 2>&1; then
  : >> "$LOG_FILE"
  KEY_SED_FILE=$(umask 077; mktemp) || die "cannot create key-redact sed script"
  chmod 600 "$KEY_SED_FILE"
  key_redact_sed "$API_KEYS" > "$KEY_SED_FILE"
  [ -s "$KEY_SED_FILE" ] || printf 's/^//\n' > "$KEY_SED_FILE"
  # background model downloads (start.sh MODELS_BG) show their progress here too
  if [ -f "$ROOT/.cache/fetch-models.log" ] && [ -s "$ROOT/.cache/pending-models" ]; then
    ( tail -n 0 -F "$LOG_FILE" "$ROOT/.cache/fetch-models.log" 2>/dev/null | { if command -v stdbuf >/dev/null 2>&1; then stdbuf -o0 tr '\r' '\n'; else cat; fi; } | sed -u -e '/^==> .* <==$/d' -e '/^$/d' -f "$KEY_SED_FILE" -e 's/^/  | /' >&2 ) &
  else
    ( tail -n +1 -F "$LOG_FILE" 2>/dev/null | sed -u -f "$KEY_SED_FILE" -e 's/^/  | /' >&2 ) &
  fi
  LIVE_TAIL_PID=$!
fi
stop_live_tail() { if [ -n "$LIVE_TAIL_PID" ]; then pkill -P "$LIVE_TAIL_PID" 2>/dev/null || true; kill "$LIVE_TAIL_PID" 2>/dev/null || true; fi; LIVE_TAIL_PID=""; if [ -n "${KEY_SED_FILE:-}" ]; then rm -f "$KEY_SED_FILE"; KEY_SED_FILE=""; fi; return 0; }
ready_probe() {
  command -v curl >/dev/null 2>&1 || return 0
  ( t0=$(date +%s); next=$READY_EVERY
    while :; do
      kill -0 "$SERVER_PID" 2>/dev/null || { echo "exited" > "$STUCK_FILE"; exit 0; }
      el=$(( $(date +%s) - t0 ))
      if [ "$READY_TIMEOUT" -gt 0 ] && [ "$el" -ge "$READY_TIMEOUT" ]; then
        echo "serve.sh: not ready after ${el}s (READY_TIMEOUT=$READY_TIMEOUT): llama-server (pid $SERVER_PID) still runs but has not answered /health on port $PORT. See $LOG_FILE; set READY_TIMEOUT=0 (no limit) or a larger value and restart" >&2
        echo "timeout ${el}" > "$STUCK_FILE"
        exit 0
      fi
      if [ "$el" -ge "$next" ]; then
        lim="no limit"; [ "$READY_TIMEOUT" -gt 0 ] && lim="limit ${READY_TIMEOUT}s"
        stage="starting"; said_listening && stage="listening, waiting for /health"
        echo "serve.sh: still starting (${el}s, $lim): $stage" >&2
        next=$((next + READY_EVERY))
      fi
      if said_listening && curl -s -o /dev/null --max-time 2 "http://$PROBE_URL_HOST:$PORT/health"; then
        owner=0
        listener_is_ours || owner=$?
        if [ "$owner" = 1 ]; then
          warn "port $PORT answers, but not from this server (pid $SERVER_PID)"
          exit 0
        fi
        # authenticated probe: /health needs no key, so also prove the key works. A 401 is a
        # key mismatch (misconfiguration), never "no server"; say so loudly and do not go ready
        code=$(printf 'header = "Authorization: Bearer %s"\n' "$(instance_key_first "$API_KEY_FILE")" |
          curl -s -K - -o /dev/null -w '%{http_code}' --max-time 5 "http://$PROBE_URL_HOST:$PORT/v1/models" || true)
        if [ "$code" = 401 ] || [ "$code" = 403 ]; then
          echo "serve.sh: ERROR: the server on port $PORT rejects the instance key in $API_KEY_FILE (HTTP $code). This is a key misconfiguration, not a missing server: do not start another one. Check LLAMA_API_KEY / API_KEY_FILE." >&2
          exit 0
        fi
        kill -0 "$SERVER_PID" 2>/dev/null || exit 0
        rm -f "$STUCK_FILE"
        printf '%s %s\n' "$PORT" "$SERVER_PID" > "$READY_FILE.tmp" && mv -f "$READY_FILE.tmp" "$READY_FILE"
        echo "serve.sh: listening on http://$PROBE_URL_HOST:$PORT (pid $SERVER_PID)" >&2
        pubs=$(public_hosts "$HOST")
        if [ -n "$pubs" ]; then
          printf '%s\n' "$pubs" | while IFS= read -r h; do
            [ -n "$h" ] || continue
            echo "serve.sh: also on http://$(url_host "$h"):$PORT" >&2
          done
          echo "serve.sh: $(t "Other machines can use these addresses. The API key is sent as plain HTTP.")" >&2
        else
          case ",$(bind_hosts "$HOST")," in
            *,0.0.0.0,*|*,::,*)
              echo "serve.sh: $(t "Other machines can connect to this machine on this port. The API key is sent as plain HTTP.")" >&2
              ;;
          esac
        fi
        exit 0
      fi
      sleep 1
    done
  ) &
}
ready_probe
# log manifest: every process this script starts writes to a named file listed here
# (name<TAB>path); scripts/cockpit.py tails them. Router children log through the router
# with a "[pid name:port]" prefix (LLAMA_LOG_PID=1).
LOG_MANIFEST=$ROOT/.cache/logs.manifest
{
  printf 'router\t%s\n' "$LOG_FILE"
  [ -z "${embed_log:-}" ] || printf 'embed\t%s\n' "$embed_log"
  printf 'recover\t%s\n' "$ROOT/.cache/recover.log"
  printf 'watchdog\t%s\n' "$ROOT/.cache/watchdog.log"
  printf 'serve\t%s\n' "$ROOT/.cache/server.log"
  [ ! -f "$ROOT/.cache/fetch-models.log" ] || printf 'downloads\t%s\n' "$ROOT/.cache/fetch-models.log"
} > "$LOG_MANIFEST.tmp" && mv -f "$LOG_MANIFEST.tmp" "$LOG_MANIFEST"
while IFS="$(printf '\t')" read -r ln lp; do echo "serve.sh: logs: $ln $lp" >&2; done < "$LOG_MANIFEST"
forward() { trap '' INT TERM HUP; kill "-$1" "$SERVER_PID" 2>/dev/null || true; if [ -n "$EMBED_PID" ]; then kill "-$1" "$EMBED_PID" 2>/dev/null || true; fi; }
trap 'forward INT' INT
trap 'forward TERM' TERM
trap 'forward TERM' HUP
( trap '' INT TERM HUP
  while kill -0 "$SERVE_PID" 2>/dev/null && kill -0 "$SERVER_PID" 2>/dev/null; do
    st=$(ps -o state= -p "$SERVE_PID" 2>/dev/null || true)
    case "$st" in *Z*) break ;; esac
    sleep 2
  done
  kill -0 "$SERVER_PID" 2>/dev/null && kill -TERM "-$SERVER_PID" 2>/dev/null
  [ -n "$EMBED_PID" ] && kill -0 "$EMBED_PID" 2>/dev/null && kill -TERM "-$EMBED_PID" 2>/dev/null
  exit 0
) </dev/null >>"$ROOT/.cache/watchdog.log" 2>&1 &
# Hot-add: a role served from a model still downloading (MODELS_BG) becomes loadable the
# moment its file lands; say so, and load the decision model if it should be resident.
if [ -s "$ROOT/.cache/pending-models" ]; then
  ( trap '' INT TERM HUP
    while kill -0 "$SERVER_PID" 2>/dev/null; do
      left=0
      while IFS=$tab read -r hr hp hs; do
        [ -n "$hp" ] || continue
        if [ -f "$hp" ]; then
          [ -f "$ROOT/.cache/hotadded.$(basename "$hp")" ] && continue
          : > "$ROOT/.cache/hotadded.$(basename "$hp")"
          echo "serve.sh: hot-add: the $hr role's model $(basename "$hp") finished downloading; it is now loadable" >&2
          if [ "$hr" = decision ] && [ "${DECISION_LOAD_LATER:-0}" = 1 ]; then
            printf 'header = "Authorization: Bearer %s"\n' "$(instance_key_first "$API_KEY_FILE")" |
              curl -s -K - -o /dev/null --max-time 10 -H 'Content-Type: application/json' \
                -d '{"model":"decision"}' "http://$PROBE_URL_HOST:$PORT/models/load" || true
          fi
        else left=1; fi
      done < "$ROOT/.cache/pending-models"
      [ "$left" = 0 ] && { rm -f "$ROOT/.cache/pending-models"; exit 0; }
      sleep 3
    done
  ) &
fi

# Startup recovery. When the router is slow (READY_TIMEOUT hit) or exits before it is ready,
# a terminal user gets a menu (model, SIZING, CTX, REASONING, backend, timeout) and serve.sh
# restarts only llama-server with the change: downloads, start.sh and the cockpit keep running.
# The cockpit sends the same choices as .cache/recover.request (KEY=VALUE, whitelisted below).
# STARTUP_RECOVER=0, or no terminal, keeps the automatic behaviour (message, keep waiting / exit).
RECOVER_REQ=$ROOT/.cache/recover.request
rm -f "$RECOVER_REQ"
interactive() { [ "${STARTUP_RECOVER:-1}" != 0 ] && [ -t 0 ] && [ -t 2 ]; }
recover_ok() { # KEY VALUE: only these knobs, only plain values
  case "$1" in
    SIZING) case "$2" in monolithic|distributed) return 0 ;; esac ;;
    REASONING) case "$2" in on|off|auto) return 0 ;; esac ;;
    PROFILE) case "$2" in lowram|moderate|default) return 0 ;; esac ;;
    CTX|READY_TIMEOUT|GPU_LAYERS) case "$2" in ""|*[!0-9]*) ;; *) return 0 ;; esac ;;
    MODEL_GENERAL|MODEL_CODER|MODEL_DECISION) case "$2" in *.gguf) [ -f "$2" ] && return 0 ;; esac ;;
    LLAMA_SERVER) case "$2" in "$ROOT"/build-*/bin/llama-server|"$ROOT"/bin/*/llama-server) [ -x "$2" ] && return 0 ;; esac ;;
    ACTION) case "$2" in retry|wait) return 0 ;; esac ;;
  esac
  return 1
}
retry_server() {
  echo "serve.sh: restarting llama-server with:${RECOVER_SET:- (no change)}" >&2
  stop_live_tail
  kill -TERM "-$SERVER_PID" 2>/dev/null || kill -TERM "$SERVER_PID" 2>/dev/null || true
  [ -n "$EMBED_PID" ] && { kill -TERM "-$EMBED_PID" 2>/dev/null || kill -TERM "$EMBED_PID" 2>/dev/null || true; }
  wait "$SERVER_PID" 2>/dev/null || true
  set --; j=1
  while [ "$j" -le "$ua_n" ]; do set -- "$@" "$(cat "$ua_dir/$j")"; j=$((j + 1)); done
  trap - EXIT INT TERM HUP; cleanup
  exec sh "$ROOT/scripts/serve.sh" "$@"
}
apply_request() { # read RECOVER_REQ; returns 0 for retry, 1 for wait
  ar=1; RECOVER_SET=""
  while IFS= read -r line; do
    k=${line%%=*}; v=${line#*=}
    if recover_ok "$k" "$v"; then
      if [ "$k" = ACTION ]; then [ "$v" = retry ] && ar=0
      else export "$k=$v"; RECOVER_SET="$RECOVER_SET $k=$v"; ar=0; fi
    else warn "recover request: ignored '$k' (not an allowed setting or value)"; fi
  done < "$RECOVER_REQ"
  rm -f "$RECOVER_REQ"; return $ar
}
pick_from() { # prompt LIST(file): prints the chosen line
  n=0; while IFS= read -r o; do n=$((n + 1)); printf '    %d) %s\n' "$n" "$o" >&2; done < "$2"
  printf '  %s [1-%d]: ' "$1" "$n" >&2; read -r c || return 1
  case "$c" in ""|*[!0-9]*) return 1 ;; esac
  sed -n "${c}p" "$2"
}
recover_menu() { # $1 = why
  stop_live_tail
  RECOVER_SET=""
  while :; do
    {
      echo; echo "serve.sh: startup $1. The log above shows why. Change something and retry:"
      echo "    w) keep waiting            t) READY_TIMEOUT (now $READY_TIMEOUT)"
      echo "    m) model (general role)    s) SIZING (now $SIZING)"
      echo "    c) CTX (now ${CTX:-auto})  r) REASONING (now ${REASONING:-off})"
      echo "    b) backend / GPU layers    p) PROFILE (now $PROFILE)"
      echo "    g) retry now${RECOVER_SET:+ with$RECOVER_SET}   q) quit"
      printf '  choice: '
    } >&2
    read -r ch || return 1
    lst=$(mktemp)
    case "$ch" in
      w|W) rm -f "$lst"; return 2 ;;
      q|Q) rm -f "$lst"; return 1 ;;
      g|G) rm -f "$lst"; return 0 ;;
      t) printf '  seconds (0 = no limit): ' >&2; read -r v; recover_ok READY_TIMEOUT "$v" && { export READY_TIMEOUT=$v; RECOVER_SET="$RECOVER_SET READY_TIMEOUT=$v"; } ;;
      s) printf 'monolithic\ndistributed\n' > "$lst"; v=$(pick_from SIZING "$lst") && { export SIZING=$v; RECOVER_SET="$RECOVER_SET SIZING=$v"; } ;;
      c) printf '  context tokens (e.g. 4096): ' >&2; read -r v; recover_ok CTX "$v" && { export CTX=$v; RECOVER_SET="$RECOVER_SET CTX=$v"; } ;;
      r) printf 'off\non\nauto\n' > "$lst"; v=$(pick_from REASONING "$lst") && { export REASONING=$v; RECOVER_SET="$RECOVER_SET REASONING=$v"; } ;;
      p) printf 'lowram\nmoderate\ndefault\n' > "$lst"; v=$(pick_from PROFILE "$lst") && { export PROFILE=$v; RECOVER_SET="$RECOVER_SET PROFILE=$v"; } ;;
      m) ls "$(gguf_home)"/models/*/*.gguf "$(gguf_home)"/models-optional/*.gguf "$ROOT"/models/*/*.gguf 2>/dev/null | sort -u > "$lst"
         v=$(pick_from "GGUF for the general role" "$lst") && { export MODEL_GENERAL=$v; RECOVER_SET="$RECOVER_SET MODEL_GENERAL=$v"; } ;;
      b) { ls -d "$ROOT"/build-*/bin/llama-server "$ROOT"/bin/*/llama-server 2>/dev/null; echo "CPU only (GPU_LAYERS=0)"; } > "$lst"
         v=$(pick_from backend "$lst") && case "$v" in CPU*) export GPU_LAYERS=0; RECOVER_SET="$RECOVER_SET GPU_LAYERS=0" ;;
           *) export LLAMA_SERVER=$v; RECOVER_SET="$RECOVER_SET LLAMA_SERVER=$v" ;; esac ;;
      *) echo "  ?" >&2 ;;
    esac
    rm -f "$lst"
  done
}

status=0
while kill -0 "$SERVER_PID" 2>/dev/null; do
  [ -n "$LIVE_TAIL_PID" ] && [ -f "$READY_FILE" ] && [ "${STARTUP_LOG:-live}" != follow ] && stop_live_tail
  if [ -f "$RECOVER_REQ" ]; then
    if apply_request; then retry_server "$@"; else rm -f "$STUCK_FILE"; ready_probe; fi
  fi
  if [ -f "$STUCK_FILE" ] && interactive; then
    rm -f "$STUCK_FILE"
    rc=0; recover_menu "is slow (no answer after ${READY_TIMEOUT}s)" || rc=$?
    case "$rc" in
      0) retry_server ;;
      2) echo "serve.sh: waiting again" >&2; ready_probe ;;
      *) echo "serve.sh: leaving llama-server running (pid $SERVER_PID); Ctrl-C stops it" >&2 ;;
    esac
  fi
  sleep 1
done
wait "$SERVER_PID" 2>/dev/null && status=0 || status=$?
stop_live_tail
if [ ! -f "$READY_FILE" ] && [ "$status" != 0 ] && [ "$status" -lt 128 ]; then
  echo "serve.sh: llama-server exited (status $status) before it was ready; the log above shows why" >&2
  sleep 1
  if [ -f "$RECOVER_REQ" ] && apply_request; then retry_server; fi
  if interactive; then
    rc=0; recover_menu "failed (llama-server exited with status $status)" || rc=$?
    [ "$rc" = 0 ] && retry_server
  fi
fi
exit "$status"
