# shellcheck shell=bash
# Sourced first by build.sh and scripts/verify.sh (with $ROOT_DIR set). Makes sure
# the script runs under a suitable bash, re-executing it if necessary:
#
#  * bash >= 4.4 is required (associative arrays, mapfile, `wait` on process
#    substitutions);
#  * on macOS, whose system bash is 3.2, the pinned bash from config/packages.conf
#    is always used (built by scripts/bootstrap-bash.sh), so that the build never
#    depends on a bash from Homebrew or elsewhere on PATH.
#
# This file must stay compatible with bash 3.2.
if [ -z "${FFBUILD_BASH:-}" ]; then
    _ffbuild_need_bash=0
    [ "$(uname -s)" = Darwin ] && _ffbuild_need_bash=1
    if [ "${BASH_VERSINFO[0]}" -lt 4 ] ||
        { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
        _ffbuild_need_bash=1
    fi
    if [ "$_ffbuild_need_bash" = 1 ]; then
        exec /bin/sh "$ROOT_DIR/scripts/bootstrap-bash.sh" "$0" "$@"
    fi
    unset _ffbuild_need_bash
fi
