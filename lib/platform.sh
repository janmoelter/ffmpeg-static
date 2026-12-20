# shellcheck shell=bash
# Host platform detection and the few commands whose GNU/Linux and macOS (BSD)
# variants differ. Sourced after lib/common.sh, before config/build.conf.

case $(uname -s) in
    Linux) HOST_OS=linux ;;
    Darwin) HOST_OS=macos ;;
    *) die "unsupported host OS: $(uname -s) (supported: Linux, macOS)" ;;
esac
HOST_ARCH=$(uname -m) # x86_64, aarch64 (Linux), arm64 (macOS)

if [[ $HOST_OS == macos ]]; then
    # The SDK the build compiles and links against. Exported so that clang, ld,
    # CMake and libvpx's configure all use the same one.
    if [[ -z ${SDKROOT:-} ]]; then
        SDKROOT=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null) ||
            die "no macOS SDK found: install the Xcode Command Line Tools (xcode-select --install)"
    fi
    export SDKROOT
fi

cpu_count() { nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2; }

# sha256sum-compatible output ("<hash>  <file>") on both platforms.
if command -v sha256sum >/dev/null 2>&1; then
    sha256_files() { sha256sum -- "$@"; }
else
    sha256_files() { shasum -a 256 -- "$@"; }
fi

# sed_inplace <file> <sed arguments...>
# GNU and BSD sed disagree on the syntax of -i, so edit through a temporary file.
# Writing back with `cat >` keeps the file's permissions (e.g. of configure).
sed_inplace() {
    local file=$1
    shift
    sed "$@" "$file" >"$file.sed-tmp"
    cat "$file.sed-tmp" >"$file"
    rm -f -- "$file.sed-tmp"
}
