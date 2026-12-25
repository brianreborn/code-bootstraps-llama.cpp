#!/bin/sh
# Type ASCII into the focused Android view via adb shell input text.
#
# Spaces must be %s — not URL %20. Mixing %20 prints the literal characters "%20"
# in the field (common agent mistake when shell-escaping chat prompts).
# Literal percent signs: % -> %%
#
#   sh scripts/adb-input-text.sh "What is two times three?"
# Device from .local/android-dev.env (see android-local-dev-set-device.sh).
#
# Prefer adbmcp type_text when available; it applies the same encoding rules.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
die() { echo "adb-input-text: $*" >&2; exit 1; }
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"
[ -n "$serial" ] || die "no device; use .local/android-dev.env"
[ $# -ge 1 ] || die "usage: adb-input-text.sh TEXT..."

# Join args with spaces (one string).
text="$*"
encoded=$(printf '%s' "$text" | sed 's/%/%%/g' | sed 's/ /%s/g')
$ADB -s "$serial" shell input text "$encoded"