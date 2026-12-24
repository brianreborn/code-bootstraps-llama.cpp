#!/bin/sh
# Type ASCII into the focused Android view via adb shell input text.
#
# Spaces must be %s — not URL %20. Mixing %20 prints the literal characters "%20"
# in the field (common agent mistake when shell-escaping chat prompts).
# Literal percent signs: % -> %%
#
#   sh scripts/adb-input-text.sh "What is two times three?"
#   ADBMCP_ALLOWED_DEVICES=SERIAL sh scripts/adb-input-text.sh "hello world"
#
# Prefer adbmcp type_text when available; it applies the same encoding rules.
set -eu
die() { echo "adb-input-text: $*" >&2; exit 1; }
ADB="${ADB_PATH:-$(command -v adb 2>/dev/null || true)}"
[ -n "$ADB" ] || die "adb not found"
serial="${ADBMCP_ALLOWED_DEVICES:-}"
if [ -z "$serial" ]; then
  for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
fi
[ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"
[ $# -ge 1 ] || die "usage: adb-input-text.sh TEXT..."

# Join args with spaces (one string).
text="$*"
encoded=$(printf '%s' "$text" | sed 's/%/%%/g' | sed 's/ /%s/g')
$ADB -s "$serial" shell input text "$encoded"