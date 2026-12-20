# shellcheck shell=bash
# Logging, error handling and small generic helpers.

if [[ -t 2 ]]; then
    _C_INFO=$'\033[1;34m' _C_OK=$'\033[1;32m' _C_WARN=$'\033[1;33m' _C_ERR=$'\033[1;31m' _C_OFF=$'\033[0m'
else
    _C_INFO='' _C_OK='' _C_WARN='' _C_ERR='' _C_OFF=''
fi

log()  { printf '%s==>%s %s\n' "$_C_INFO" "$_C_OFF" "$*" >&2; }
ok()   { printf '%s  ✓%s %s\n' "$_C_OK" "$_C_OFF" "$*" >&2; }
warn() { printf '%sWARNING:%s %s\n' "$_C_WARN" "$_C_OFF" "$*" >&2; }
die()  { printf '%sERROR:%s %s\n' "$_C_ERR" "$_C_OFF" "$*" >&2; exit 1; }

# Print the failing command and its location, then abort. Installed with
#   set -Eeuo pipefail; trap on_error ERR
on_error() {
    local status=$? cmd=$BASH_COMMAND
    printf '%sERROR:%s command failed (exit %d): %s\n' "$_C_ERR" "$_C_OFF" "$status" "$cmd" >&2
    local i
    for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do
        printf '    at %s (%s:%s)\n' "${FUNCNAME[$i]}" "${BASH_SOURCE[$i]}" "${BASH_LINENO[$((i - 1))]}" >&2
    done
    exit "$status"
}

require_commands() {
    local missing=() c
    for c in "$@"; do command -v "$c" >/dev/null 2>&1 || missing+=("$c"); done
    ((${#missing[@]} == 0)) || die "required host commands not found: ${missing[*]} (see README, Prerequisites)"
}

# Recreate an empty directory.
fresh_dir() { rm -rf -- "$1" && mkdir -p -- "$1"; }

sha256_of() { sha256_files "$1" | cut -d' ' -f1; } # sha256_files: lib/platform.sh

# Membership test: in_list needle "${array[@]}"
in_list() {
    local needle=$1 x
    shift
    for x in "$@"; do [[ $x == "$needle" ]] && return 0; done
    return 1
}
