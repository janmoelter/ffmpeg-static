# shellcheck shell=bash
# Package registry, source fetching/verification and build-stamp computation.

declare -A PKG_VERSION=() PKG_URL=() PKG_SHA256=()
PKG_NAMES=()

# Registry entry, used by config/packages.conf.
pkg() {
    (($# == 4)) || die "pkg: expected 4 arguments (name version url sha256), got $#: $*"
    local name=$1
    [[ -z ${PKG_VERSION[$name]:-} ]] || die "pkg: duplicate package '$name'"
    PKG_NAMES+=("$name")
    PKG_VERSION[$name]=$2
    PKG_URL[$name]=$(V=$2 eval "printf '%s' \"$3\"")
    PKG_SHA256[$name]=$4
}

pkg_exists()  { [[ -n ${PKG_VERSION[$1]:-} ]]; }
pkg_recipe() { printf '%s/recipes/%s.sh' "$ROOT_DIR" "$1"; }
pkg_is_git() { [[ ${PKG_URL[$1]} == git+* ]]; }

pkg_check() {
    pkg_exists "$1" || die "unknown package '$1' (see config/packages.conf)"
    [[ -f $(pkg_recipe "$1") ]] || die "missing recipe $(pkg_recipe "$1")"
}

# Dependencies declared by a recipe (its `depends` array).
pkg_depends() {
    pkg_check "$1"
    # shellcheck disable=SC1090
    (depends=() && source "$(pkg_recipe "$1")" && printf '%s\n' "${depends[@]}")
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

# Versions of the host build tools, one per line. Computed once by
# init_host_tools_versions (called from build.sh after the environment is set up).
HOST_TOOLS_VERSIONS=''
init_host_tools_versions() {
    local tool line
    HOST_TOOLS_VERSIONS=$(
        for tool in "$CC" "$CXX" cmake meson ninja pkg-config autoconf automake libtoolize gperf nasm; do
            command -v "$tool" >/dev/null 2>&1 || continue
            case $tool in
                nasm) line=$(nasm -v) ;;
                *) line=$("$tool" --version 2>/dev/null | head -n1) ;;
            esac
            printf '%-11s %s\n' "$tool" "$line"
        done
    )
}

# Build key: a hash over everything that influences the result of a package build
# (its registry entry, recipe, the shared build machinery/configuration, the host
# compiler and build-tool versions, and the keys of all dependencies). A package
# is rebuilt whenever its key changes, which transitively rebuilds everything
# that links against it.
declare -A _PKG_KEY=()
_compute_key() {
    local name=$1 dep deps=() inputs=()
    [[ -n ${_PKG_KEY[$name]:-} ]] && return 0
    mapfile -t deps < <(pkg_depends "$name")
    for dep in "${deps[@]}"; do
        [[ -n $dep ]] || continue
        _compute_key "$dep"
        inputs+=("$dep=${_PKG_KEY[$dep]}")
    done
    _PKG_KEY[$name]=$(
        {
            printf '%s\n' "$name" "${PKG_VERSION[$name]}" "${PKG_URL[$name]}" "${PKG_SHA256[$name]}"
            printf '%s\n' "${inputs[@]}" "$OPT_CFLAGS" "$SOURCE_DATE_EPOCH" "$(uname -m)"
            printf '%s\n' "$HOST_TOOLS_VERSIONS"
            cat "$(pkg_recipe "$name")" "$ROOT_DIR"/lib/{buildsys,env}.sh "$ROOT_DIR/config/build.conf"
        } | sha256sum | cut -c1-16
    )
}
pkg_key() { _compute_key "$1" && printf '%s' "${_PKG_KEY[$1]}"; }
