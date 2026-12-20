# shellcheck shell=bash
# Package registry, source fetching/verification and build-stamp computation.

declare -A PKG_VERSION=() PKG_URL=() PKG_SHA256=() PKG_KIND=()
PKG_NAMES=()

# Registry entries, used by config/packages.conf:
#   pkg        libraries and FFmpeg (recipes/<name>.sh)
#   tool       build tools installed into $TOOLS_DIR (recipes/tools/<name>.sh)
#   bootstrap  bash, built by scripts/bootstrap-bash.sh before anything else
pkg()       { _pkg_register lib "$@"; }
tool()      { _pkg_register tool "$@"; }
bootstrap() { _pkg_register bootstrap "$@"; }

_pkg_register() {
    local kind=$1
    shift
    (($# == 4)) || die "$kind: expected 4 arguments (name version url sha256), got $#: $*"
    local name=$1
    [[ -z ${PKG_VERSION[$name]:-} ]] || die "$kind: duplicate package '$name'"
    PKG_NAMES+=("$name")
    PKG_KIND[$name]=$kind
    PKG_VERSION[$name]=$2
    PKG_URL[$name]=$(V=$2 eval "printf '%s' \"$3\"")
    PKG_SHA256[$name]=$4
}

pkg_exists() { [[ -n ${PKG_VERSION[$1]:-} ]]; }
pkg_is_git() { [[ ${PKG_URL[$1]} == git+* ]]; }
pkg_recipe() {
    case ${PKG_KIND[$1]} in
        tool) printf '%s/recipes/tools/%s.sh' "$ROOT_DIR" "$1" ;;
        bootstrap) printf '%s/scripts/bootstrap-%s.sh' "$ROOT_DIR" "$1" ;;
        *) printf '%s/recipes/%s.sh' "$ROOT_DIR" "$1" ;;
    esac
}

pkg_check() {
    pkg_exists "$1" || die "unknown package '$1' (see config/packages.conf)"
    [[ -f $(pkg_recipe "$1") ]] || die "missing recipe $(pkg_recipe "$1")"
}

# Is the package part of the build on this platform? (Libraries always; tools if
# listed in BUILD_TOOLS; the bash bootstrap on macOS.)
pkg_used() {
    case ${PKG_KIND[$1]} in
        tool) in_list "$1" "${BUILD_TOOLS[@]}" ;;
        bootstrap) [[ $HOST_OS == macos ]] ;;
        *) return 0 ;;
    esac
}

# Dependencies declared by a recipe (its `depends` array).
pkg_depends() {
    pkg_check "$1"
    [[ ${PKG_KIND[$1]} != bootstrap ]] || return 0
    # shellcheck disable=SC1090
    (depends=() && source "$(pkg_recipe "$1")" && printf '%s\n' "${depends[@]}")
}

# Everything that must be built before a package: its declared dependencies and,
# for libraries and FFmpeg, all build tools.
pkg_all_deps() {
    pkg_depends "$1"
    [[ ${PKG_KIND[$1]} != lib ]] || printf '%s\n' "${BUILD_TOOLS[@]}"
}

# Location of the downloaded source: an archive file or a bare git mirror.
pkg_download_path() {
    local name=$1 url=${PKG_URL[$1]}
    if pkg_is_git "$name"; then
        printf '%s/%s.git' "$DOWNLOAD_DIR" "$name"
    else
        local file=${url##*/} ext
        case $file in
            *.tar.*) ext=tar.${file##*.tar.} ;;
            *.tgz) ext=tar.gz ;;
            *) die "$name: unsupported archive type: $file" ;;
        esac
        printf '%s/%s-%s.%s' "$DOWNLOAD_DIR" "$name" "${PKG_VERSION[$name]}" "$ext"
    fi
}

# Download (if needed) and verify the source of a package.
fetch_source() {
    local name=$1 url=${PKG_URL[$1]} version=${PKG_VERSION[$1]} expected=${PKG_SHA256[$1]}
    local dest
    dest=$(pkg_download_path "$name")
    mkdir -p "$DOWNLOAD_DIR"

    if pkg_is_git "$name"; then
        [[ $expected == git ]] || die "$name: git sources must use 'git' as checksum"
        [[ $version =~ ^[0-9a-f]{40}$ ]] || die "$name: git version must be a full commit id"
        if [[ ! -d $dest ]]; then
            log "$name: cloning ${url#git+}"
            git clone --quiet --bare "${url#git+}" "$dest.tmp" && mv "$dest.tmp" "$dest"
        fi
        if ! git -C "$dest" cat-file -e "$version^{commit}" 2>/dev/null; then
            log "$name: fetching updates"
            git -C "$dest" fetch --quiet origin '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
            git -C "$dest" cat-file -e "$version^{commit}" 2>/dev/null ||
                die "$name: commit $version not found in ${url#git+}"
        fi
        return 0
    fi

    if [[ ! -f $dest ]]; then
        log "$name: downloading $url"
        curl --fail --location --silent --show-error --retry 4 --retry-delay 3 --retry-all-errors \
            --connect-timeout 30 --output "$dest.part" "$url"
        mv "$dest.part" "$dest"
    fi
    local actual
    actual=$(sha256_of "$dest")
    if [[ -z $expected ]]; then
        die "$name: no checksum configured. Verify the download and set it in config/packages.conf:
       sha256 = $actual  ($dest)"
    elif [[ $actual != "$expected" ]]; then
        mv "$dest" "$dest.bad"
        die "$name: checksum mismatch for $url
       expected $expected
       actual   $actual   (moved to $dest.bad)"
    fi
}

# Extract a fetched source into a fresh directory.
extract_source() {
    local name=$1 dest=$2 src
    src=$(pkg_download_path "$name")
    fresh_dir "$dest"
    if pkg_is_git "$name"; then
        git clone --quiet --no-checkout "$src" "$dest"
        git -C "$dest" -c advice.detachedHead=false checkout --quiet "${PKG_VERSION[$name]}"
    else
        tar -xf "$src" -C "$dest" --strip-components=1 --no-same-owner
    fi
}

# Versions of the host toolchain, one per line. Computed once by
# init_host_tools_versions (called from build.sh after the environment is set up).
# The pinned build tools are covered by their own build keys instead.
HOST_TOOLS_VERSIONS=''
init_host_tools_versions() {
    local tool
    HOST_TOOLS_VERSIONS=$(
        for tool in "$CC" "$CXX" cmake python3; do
            printf '%-11s %s\n' "$tool" "$("$tool" --version 2>&1 | head -n1)"
        done
        if [[ $HOST_OS == macos ]]; then
            printf '%-11s %s\n' "SDK" "macOS $(xcrun --sdk macosx --show-sdk-version) ($SDKROOT)"
            printf '%-11s %s\n' "target" "macOS $MACOSX_DEPLOYMENT_TARGET"
        fi
    )
}

# Build key: a hash over everything that influences the result of a package build
# (its registry entry, recipe, the shared build machinery/configuration, the host
# toolchain versions, and the keys of all dependencies, which for libraries
# include the build tools). A package is rebuilt whenever its key changes, which
# transitively rebuilds everything that links against it.
declare -A _PKG_KEY=()
_compute_key() {
    local name=$1 dep deps=() inputs=()
    [[ -n ${_PKG_KEY[$name]:-} ]] && return 0
    mapfile -t deps < <(pkg_all_deps "$name")
    for dep in "${deps[@]}"; do
        [[ -n $dep ]] || continue
        _compute_key "$dep"
        inputs+=("$dep=${_PKG_KEY[$dep]}")
    done
    _PKG_KEY[$name]=$(
        {
            printf '%s\n' "$name" "${PKG_VERSION[$name]}" "${PKG_URL[$name]}" "${PKG_SHA256[$name]}"
            printf '%s\n' "${inputs[@]}" "$OPT_CFLAGS" "$SOURCE_DATE_EPOCH" "$HOST_OS" "$HOST_ARCH"
            printf '%s\n' "$HOST_TOOLS_VERSIONS"
            cat "$(pkg_recipe "$name")" "$ROOT_DIR"/lib/{buildsys,env,platform}.sh "$ROOT_DIR/config/build.conf"
        } | sha256_files - | cut -c1-16
    )
}
pkg_key() { _compute_key "$1" && printf '%s' "${_PKG_KEY[$1]}"; }
