#!/bin/sh
# Build the pinned bash ("bootstrap bash ..." in config/packages.conf) into
# $WORK_DIR/bootstrap and run the given script with it:
#
#     scripts/bootstrap-bash.sh <script> [args...]
#
# Called automatically by lib/bash-guard.sh. The build scripts need bash >= 4.4,
# and macOS ships bash 3.2. Plain POSIX sh, because it runs before any suitable
# bash exists.
set -eu

[ $# -ge 1 ] || { echo "usage: $0 <script> [args...]" >&2; exit 2; }
script=$1
shift

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
WORK_DIR=${WORK_DIR:-$ROOT_DIR/work}
PREFIX_DIR=$WORK_DIR/bootstrap
BASH_BIN=$PREFIX_DIR/bin/bash

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*" >&2; }

# The pinned bash is only used to run the build scripts, not linked into anything,
# but it should still not see Homebrew or other third-party prefixes. The original
# PATH is restored for the script: lib/env.sh looks up the allowed host tools
# (HOST_PATH_TOOLS, e.g. cmake) in it before restricting PATH itself.
ORIG_PATH=$PATH
if [ "$(uname -s)" = Darwin ]; then
    PATH=/usr/bin:/bin:/usr/sbin:/sbin
    export PATH
fi

# Registry entry: bootstrap bash <version> '<url-template>' <sha256>
# (backslash continuation lines are joined first).
entry=$(awk '{ if (sub(/\\$/, "")) { buf = buf $0; next } print buf $0; buf = "" }' \
    "$ROOT_DIR/config/packages.conf" | awk '$1 == "bootstrap" && $2 == "bash"')
[ -n "$entry" ] || die "no 'bootstrap bash' entry in config/packages.conf"
read -r _ _ version url_template expected <<EOF
$entry
EOF
url_template=$(printf '%s' "$url_template" | tr -d "'")
V=$version
url=
eval "url=\"$url_template\""

stamp_value="$version $expected"
if [ -x "$BASH_BIN" ] && [ "$(cat "$PREFIX_DIR/bash.stamp" 2>/dev/null)" = "$stamp_value" ]; then
    :
else
    case $url in
        *.tar.*) archive=$WORK_DIR/downloads/bash-$version.tar.${url##*.tar.} ;;
        *) die "bash: unsupported archive type: $url" ;;
    esac
    mkdir -p "$WORK_DIR/downloads" "$WORK_DIR/logs"
    if [ ! -f "$archive" ]; then
        log "bash: downloading $url"
        curl --fail --location --silent --show-error --retry 4 --retry-delay 3 \
            --connect-timeout 30 --output "$archive.part" "$url"
        mv "$archive.part" "$archive"
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum "$archive" | cut -d' ' -f1)
    else
        actual=$(shasum -a 256 "$archive" | cut -d' ' -f1)
    fi
    if [ "$actual" != "$expected" ]; then
        mv "$archive" "$archive.bad"
        die "bash: checksum mismatch for $url
       expected $expected
       actual   $actual   (moved to $archive.bad)"
    fi

    log "Bootstrapping bash $version (needed to run the build scripts)"
    jobs=${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)}
    src=$WORK_DIR/bootstrap-src
    logfile=$WORK_DIR/logs/bootstrap-bash.log
    rm -rf "$src" "$PREFIX_DIR"
    mkdir -p "$src" "$PREFIX_DIR/bin"
    tar -xf "$archive" -C "$src" --strip-components=1
    if ! (
        cd "$src" &&
            LC_ALL=C ./configure --without-bash-malloc --disable-nls &&
            make -j"$jobs" bash
    ) >"$logfile" 2>&1; then
        tail -n 40 "$logfile" >&2
        die "bash: bootstrap build failed; full log: $logfile"
    fi
    cp "$src/bash" "$BASH_BIN"
    rm -rf "$src"
    printf '%s\n' "$stamp_value" >"$PREFIX_DIR/bash.stamp"
    printf '  \342\234\223 bash %s bootstrapped\n' "$version" >&2
fi

FFBUILD_BASH=$BASH_BIN
PATH=$ORIG_PATH
export FFBUILD_BASH PATH
exec "$BASH_BIN" "$script" "$@"
