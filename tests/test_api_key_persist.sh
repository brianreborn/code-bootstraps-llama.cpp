#!/bin/sh
# scripts/lib/instance-key.sh: one stable key per port, concurrent first starts agree,
# never rotated, legacy .secrets key adopted, dir 700 / file 600, no temp left.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
die() { echo "$*" >&2; exit 1; }
export XDG_CONFIG_HOME=$d/xdg HOME=$d
unset API_KEY_FILE || true
. "$ROOT/scripts/lib/instance-key.sh"
f=$(instance_key_file 9931)
[ "$f" = "$d/xdg/familia/instances/9931/api-keys" ] || die "FAIL: path $f"
run() { ( instance_key_ensure "$f" ""; instance_key_first "$f" ) ; }
for i in 1 2 3 4 5 6; do run > "$d/out.$i" 2>/dev/null & done; wait
n=$(cat "$d"/out.* | sort -u | wc -l); [ "$n" -eq 1 ] || die "FAIL: $n different keys"
k1=$(cat "$d/out.1"); [ "$(run 2>/dev/null)" = "$k1" ] || die "FAIL: key regenerated"
[ "$(stat -c %a "$f")" = 600 ] || die "FAIL: file mode"
[ "$(stat -c %a "$(dirname "$f")")" = 700 ] || die "FAIL: dir mode"
ls -a "$(dirname "$f")" | grep -q tmp && die "FAIL: temp left"
# another port is another instance with its own key
g=$(instance_key_file 9932); instance_key_ensure "$g" "" 2>/dev/null
[ "$(instance_key_first "$g")" != "$k1" ] || die "FAIL: ports share a key"
# legacy checkout key is adopted, not replaced
mkdir -p "$d/legacy"; printf '# x\nlegacykey\n' > "$d/legacy/api-keys"
h=$(instance_key_file 9933); instance_key_ensure "$h" "$d/legacy/api-keys" 2>/dev/null
[ "$(instance_key_first "$h")" = legacykey ] || die "FAIL: legacy not adopted"
mkdir "$d/shim"; printf '#!/bin/sh\nexit 1\n' > "$d/shim/ln"; chmod +x "$d/shim/ln"
if [ "$(uname -s)" = Linux ] && command -v python3 >/dev/null 2>&1 &&
   python3 -c 'import ctypes; assert hasattr(ctypes.CDLL(None), "renameat2")' 2>/dev/null; then
  # Simulate Termux denying hard links; concurrent starts must still agree.
  a=$(instance_key_file 9941)
  runa() { ( PATH="$d/shim:$PATH"; instance_key_ensure "$a" "" && instance_key_first "$a" ); }
  pids=""
  for i in 1 2 3 4 5 6; do runa > "$d/aout.$i" 2>/dev/null & pids="$pids $!"; done
  for pid in $pids; do wait "$pid" || die "FAIL: no-link writer failed"; done
  n=$(cat "$d"/aout.* | sort -u | wc -l); [ "$n" -eq 1 ] || die "FAIL: no-link keys differ"
  ka=$(cat "$d/aout.1"); [ -n "$ka" ] || die "FAIL: no-link key empty"
  [ "$(runa 2>/dev/null)" = "$ka" ] || die "FAIL: no-link key regenerated"
  [ "$(stat -c %a "$a")" = 600 ] || die "FAIL: no-link file mode"
  for tmp in "$(dirname "$a")"/.api-keys.*; do
    [ ! -e "$tmp" ] || die "FAIL: no-link temp left"
  done

  printf old > "$d/existing"; printf new > "$d/candidate"
  if instance_key_rename_no_replace "$d/candidate" "$d/existing"; then
    die "FAIL: rename replaced existing key"
  else
    [ "$?" -eq 3 ] || die "FAIL: rename did not report existing key"
  fi
  [ "$(cat "$d/existing")" = old ] || die "FAIL: existing key overwritten"

  # Compete with a writer that uses O_EXCL rather than this shell helper.
  m=$(instance_key_file 9944); mkdir -p "$(dirname "$m")"
  runmixed() { ( PATH="$d/shim:$PATH"; instance_key_ensure "$m" "" && instance_key_first "$m" ); }
  python3 - "$m" <<'PY' &
import os
import sys
try:
    fd = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
except FileExistsError:
    pass
else:
    os.write(fd, b"external-winner\n")
    os.close(fd)
PY
  writer=$!
  pids=""
  for i in 1 2 3 4 5 6; do runmixed > "$d/mout.$i" 2>/dev/null & pids="$pids $!"; done
  wait "$writer" || die "FAIL: competing writer failed"
  for pid in $pids; do wait "$pid" || die "FAIL: mixed writer failed"; done
  n=$(cat "$d"/mout.* | sort -u | wc -l); [ "$n" -eq 1 ] || die "FAIL: mixed keys differ"
  [ "$(cat "$d/mout.1")" = "$(instance_key_first "$m")" ] || die "FAIL: mixed key overwritten"
else
  echo "SKIP: Linux renameat2 unavailable"
fi
# A pre-existing empty file must not be overwritten.
b=$(instance_key_file 9942); mkdir -p "$(dirname "$b")"; : > "$b"
if ( PATH="$d/shim:$PATH"; instance_key_ensure "$b" "" ) >/dev/null 2>&1; then
  die "FAIL: empty pre-existing key accepted"
fi
[ ! -s "$b" ] || die "FAIL: empty pre-existing key overwritten"
# Missing fallback support must fail without leaving a key.
printf '#!/bin/sh\nexit 1\n' > "$d/shim/python3"; chmod +x "$d/shim/python3"
c=$(instance_key_file 9943)
if ( PATH="$d/shim:$PATH"; instance_key_ensure "$c" "" ) >/dev/null 2>&1; then
  die "FAIL: unavailable fallback accepted"
fi
[ ! -e "$c" ] || die "FAIL: unavailable fallback left a key"
# Failure to prepare the key directory is reported.
: > "$d/notadir"
if instance_key_ensure "$d/notadir/api-keys" "" >/dev/null 2>&1; then
  die "FAIL: uncreatable directory accepted"
fi
echo "test_api_key_persist: ok"
