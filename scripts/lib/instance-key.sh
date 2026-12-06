# shellcheck shell=sh
# One stable API key per llama-server instance (port). Sourced by serve.sh and start.sh.
# See docs/api-key-design.md. Invariants: the key lives at
#   ${XDG_CONFIG_HOME:-~/.config}/familia/instances/<port>/api-keys   (dir 700, file 600)
# it is created atomically only when missing, and it is never rotated on startup.

instance_key_dir() { # <port>
  printf '%s/familia/instances/%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}" "$1"
}

instance_key_file() { # <port>; API_KEY_FILE overrides
  if [ -n "${API_KEY_FILE:-}" ]; then printf '%s\n' "$API_KEY_FILE"; else printf '%s/api-keys\n' "$(instance_key_dir "$1")"; fi
}

# Linux/Android can forbid hard links; renameat2 still publishes without replacing a winner.
instance_key_rename_no_replace() {
  command -v python3 >/dev/null 2>&1 || return 1
  python3 - "$1" "$2" <<'PY'
import ctypes
import errno
import os
import sys

try:
    rename = ctypes.CDLL(None, use_errno=True).renameat2
    rename.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    if rename(-100, os.fsencode(sys.argv[1]), -100, os.fsencode(sys.argv[2]), 1) == 0:
        sys.exit(0)
    if ctypes.get_errno() == errno.EEXIST:
        sys.exit(3)
except (AttributeError, OSError):
    pass
sys.exit(1)
PY
}

# instance_key_ensure <file> [legacy-file]: create <file> if missing (adopting the legacy
# checkout key so existing browsers keep working), never overwrite. Prints nothing.
instance_key_ensure() {
  _kf=$1; _legacy=${2:-}
  _kd=$(dirname "$_kf")
  if ! { ( umask 077; mkdir -p "$_kd" ) && chmod 700 "$_kd"; }; then
    echo "instance-key: ERROR: cannot prepare key directory $_kd" >&2
    return 1
  fi
  if [ ! -s "$_kf" ]; then
    _tmp=$(umask 077; mktemp "$_kd/.api-keys.XXXXXXXX") || return 1
    if ! ( umask 077
      if [ -n "$_legacy" ] && [ -s "$_legacy" ] && grep -q -v -e '^#' -e '^[[:space:]]*$' "$_legacy"; then
        cat "$_legacy"
      else
        _random=$(od -An -tx1 -N24 /dev/urandom) || exit 1
        _random=$(printf '%s' "$_random" | tr -d ' \n')
        [ "${#_random}" -eq 48 ] || exit 1
        printf '# llama-server API key(s), one per line\n%s\n' "$_random"
      fi > "$_tmp" ); then
      rm -f "$_tmp"
      return 1
    fi
    if ln "$_tmp" "$_kf" 2>/dev/null; then
      echo "instance-key: created $_kf" >&2
    elif [ -e "$_kf" ] || [ -L "$_kf" ]; then
      :
    elif instance_key_rename_no_replace "$_tmp" "$_kf"; then
      echo "instance-key: created $_kf" >&2
    else
      _rc=$?
      if [ "$_rc" -ne 3 ]; then
        rm -f "$_tmp"
        echo "instance-key: ERROR: cannot publish key file $_kf" >&2
        return 1
      fi
    fi
    rm -f "$_tmp"
  fi
  _tries=0
  while [ -z "$(instance_key_first "$_kf")" ] && [ "$_tries" -lt 20 ]; do
    _tries=$((_tries + 1))
    sleep 0.1
  done
  if [ -z "$(instance_key_first "$_kf")" ]; then
    echo "instance-key: ERROR: key file $_kf is empty or unavailable" >&2
    return 1
  fi
  chmod 600 "$_kf"
}

instance_key_first() { # <file>
  grep -v -e '^#' -e '^[[:space:]]*$' "$1" 2>/dev/null | tr -d ' \r' | head -n 1
}

# issue #38: never log a full key. key_mask <key> -> ****<last4>
key_mask() { _k=$1; [ ${#_k} -gt 4 ] && printf '****%s\n' "${_k#"${_k%????}"}" || printf '****\n'; }
# key_redact_sed <comma-list>: prints a sed script that masks every listed key.
# Keys are matched literally: only BRE specials ([ ] \ . * ^ $) and the / delimiter are
# escaped (escaping other punctuation would turn \+ \( \| \? into GNU operators), & / \ are
# escaped in the replacement, and longer keys go first so a key that contains another is
# fully hidden. If the script still fails to compile, fall back to hiding whole lines so
# the live log keeps running and never shows a key.
key_redact_sed() {
  _out=$(printf '%s\n' "$1" | tr ',' '\n' | awk 'length { print length "\t" $0 }' | sort -rn | cut -f2- |
    while IFS= read -r _k; do
      _p=$(printf '%s\n' "$_k" | sed 's/[][\\.*^$/]/\\&/g')
      _r=$(key_mask "$_k" | sed 's/[\\/&]/\\&/g')
      printf 's/%s/%s/g;' "$_p" "$_r"
    done)
  _out=${_out%;}
  # Compile-check with sed -f on a 0600 temp file so the keys never appear in argv.
  # If mktemp is unavailable, hide the whole line rather than fall back to sed -e.
  if [ -n "$_out" ]; then
    _tf=$(umask 077; mktemp 2>/dev/null) || _tf=
    if [ -n "$_tf" ]; then
      chmod 600 "$_tf"
      printf '%s\n' "$_out" > "$_tf"
      if ! printf 'x\n' | sed -f "$_tf" >/dev/null 2>&1; then
        _out='s/.*/[line hidden: key redaction failed]/'
      fi
      rm -f "$_tf"
    else
      _out='s/.*/[line hidden: key redaction failed]/'
    fi
  fi
  printf '%s\n' "$_out"
}
