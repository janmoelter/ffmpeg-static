#!/usr/bin/env bash
# Reproducible FFmpeg build with statically linked libraries (fully static on
# Linux). See README.md.
set -Eeuo pipefail
shopt -s nullglob

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$ROOT_DIR/lib/bash-guard.sh" # may re-execute this script under the pinned bash

source "$ROOT_DIR/lib/common.sh"
source "$ROOT_DIR/lib/platform.sh"
source "$ROOT_DIR/lib/packages.sh"
source "$ROOT_DIR/lib/env.sh"
trap on_error ERR

usage() {
    cat <<USAGE
Usage: ./build.sh [options] [command] [package...]

Commands:
  all                 build tools, libraries and FFmpeg, then verify (default)
  build <pkg>...      build the given packages (and their dependencies)
  fetch [pkg]...      download and verify sources (all packages used on this
                      platform if none given)
  verify              check the binaries in dist/ (static linkage, flags, features)
  list                show packages, versions and build status
  clean               remove src/, build/, stage/ and logs/ (keeps downloads,
                      prefixes and dist/)
  distclean           remove everything generated except downloads/

Options:
  -j, --jobs N        parallel jobs (default: \$JOBS or nproc, now $JOBS)
  -f, --force         rebuild the named packages even if they are up to date
  -v, --verbose       stream build output to the terminal (always logged)
  -h, --help          show this help
USAGE
}

# --- package runner -------------------------------------------------------------

declare -A _VISITING=() _DONE=()
FORCE_PKGS=()

install_prefix_for() {
    if [[ $1 == ffmpeg ]]; then echo "$DIST_DIR"
    elif [[ ${PKG_KIND[$1]} == tool ]]; then echo "$TOOLS_DIR"
    else echo "$PREFIX"
    fi
}

# Are all files of the last install still there? (dist/ or a prefix may have
# been deleted, or restored only partially from a CI cache.)
install_intact() {
    local manifest=$STATE_DIR/$1.manifest prefix f
    prefix=$(install_prefix_for "$1")
    [[ -f $manifest ]] || return 1
    while IFS= read -r f; do
        [[ -e $prefix/$f || -L $prefix/$f ]] || return 1
    done <"$manifest"
}

# Remove the files a previous build of this package installed, so that an
# upgrade never leaves stale headers or libraries behind.
uninstall_previous() {
    local manifest=$STATE_DIR/$1.manifest prefix=$2 f
    [[ -f $manifest ]] || return 0
    while IFS= read -r f; do rm -f -- "$prefix/$f"; done <"$manifest"
    rm -f -- "$manifest" "$STATE_DIR/$1.stamp"
}

# Merge $STAGE$prefix into $prefix and record what was installed.
merge_stage() {
    local name=$1 stage=$2 prefix=$3
    local staged=$stage$prefix
    [[ -d $staged ]] || die "$name: nothing was installed into $staged"
    # Libtool archives hard-code absolute paths and are useless for static linking.
    find "$staged" -name '*.la' -delete
    if [[ $prefix == "$PREFIX" ]]; then
        local shared
        shared=$(find "$staged" -name '*.so' -o -name '*.so.*' -o -name '*.dylib' | head -n5)
        [[ -z $shared ]] || die "$name: shared libraries were built (static only expected):
$shared"
    fi
    (cd "$staged" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort) >"$STATE_DIR/$name.manifest"
    mkdir -p "$prefix"
    cp -a "$staged/." "$prefix/"
}

build_package() {
    local name=$1 dep
    [[ -n ${_DONE[$name]:-} ]] && return 0
    [[ -z ${_VISITING[$name]:-} ]] || die "dependency cycle involving '$name'"
    pkg_check "$name"
    [[ ${PKG_KIND[$name]} != bootstrap ]] || die "$name is bootstrapped by $(pkg_recipe "$name"), not built as a package"
    pkg_used "$name" || die "$name is not used on this platform (see BUILD_TOOLS in config/build.conf)"
    _VISITING[$name]=1

    local deps=()
    mapfile -t deps < <(pkg_all_deps "$name")
    for dep in "${deps[@]}"; do
        [[ -n $dep ]] && build_package "$dep"
    done

    _compute_key "$name"
    local key=${_PKG_KEY[$name]} stamp=$STATE_DIR/$name.stamp
    local version=${PKG_VERSION[$name]}
    if [[ -f $stamp && $(<"$stamp") == "$key" ]] && install_intact "$name" &&
        ! in_list "$name" "${FORCE_PKGS[@]}"; then
        ok "$name $version is up to date"
    else
        run_recipe "$name" "$key"
    fi
    unset "_VISITING[$name]"
    _DONE[$name]=1
}

run_recipe() {
    local name=$1 key=$2 version=${PKG_VERSION[$1]}
    local prefix src build stage logfile
    prefix=$(install_prefix_for "$name")
    if [[ $name == ffmpeg ]]; then
        src=$FFMPEG_SRC_DIR build=$FFMPEG_BUILD_DIR
    else
        src=$SRC_DIR/$name build=$BUILD_DIR/$name
    fi
    stage=$STAGE_DIR/$name
    logfile=$LOG_DIR/$name.log

    log "Building $name $version"
    fetch_source "$name"
    uninstall_previous "$name" "$prefix"
    extract_source "$name" "$src"
    fresh_dir "$build"
    fresh_dir "$stage"
    mkdir -p "$LOG_DIR" "$STATE_DIR"

    # The recipe must not run in a conditional context (`cmd || ...`): bash would
    # silently disable `set -e` inside it. Errexit and the ERR trap are suspended
    # in the parent only while the subshell runs, and the status collected.
    local start=$SECONDS status
    set +e
    trap - ERR
    (
        set -Eeuo pipefail
        trap on_error ERR
        NAME=$name VERSION=$version SRC=$src BUILD=$build STAGE=$stage INSTALL_PREFIX=$prefix
        export NAME VERSION SRC BUILD STAGE INSTALL_PREFIX JOBS
        # WORK_DIR/DIST_DIR may come from the environment; third-party makefiles
        # must not see them (libvpx installs into $(DIST_DIR) when it is set).
        export -n WORK_DIR DIST_DIR
        source "$ROOT_DIR/lib/buildsys.sh"
        # shellcheck disable=SC1090
        source "$(pkg_recipe "$name")"
        cd "$SRC"
        build
    ) > >(if [[ $VERBOSE == 1 ]]; then tee "$logfile"; else cat >"$logfile"; fi) 2>&1
    status=$?
    wait $! 2>/dev/null  # let the logger flush
    set -e
    trap on_error ERR

    if ((status != 0)); then
        printf '\n----- last 40 lines of %s -----\n' "$logfile" >&2
        tail -n 40 "$logfile" >&2 || true
        die "$name: build failed (exit $status); full log: $logfile"
    fi
    merge_stage "$name" "$stage" "$prefix"
    rm -rf -- "$stage"
    printf '%s\n' "$key" >"$STATE_DIR/$name.stamp"
    ok "$name $version built in $((SECONDS - start))s"
}

# --- commands ---------------------------------------------------------------------

cmd_fetch() {
    local names=("$@") name failed=0
    if ((${#names[@]} == 0)); then
        for name in "${PKG_NAMES[@]}"; do
            if pkg_used "$name"; then names+=("$name"); fi
        done
    fi
    for name in "${names[@]}"; do
        pkg_check "$name"
        (fetch_source "$name") || failed=1
    done
    ((failed == 0)) || die "some sources could not be fetched or verified"
    ok "all requested sources are present and verified"
}

cmd_list() {
    local name state key
    printf '%-12s %-42s %s\n' PACKAGE VERSION STATUS
    for name in "${PKG_NAMES[@]}"; do
        if ! pkg_used "$name"; then state="not used on this platform"
        elif [[ ${PKG_KIND[$name]} == bootstrap ]]; then state="bootstrapped (runs the build scripts)"
        else
            _compute_key "$name"
            key=${_PKG_KEY[$name]}
            if [[ ! -f $STATE_DIR/$name.stamp ]]; then state="not built"
            elif [[ $(<"$STATE_DIR/$name.stamp") != "$key" ]]; then state="outdated"
            elif ! install_intact "$name"; then state="incomplete (installed files missing)"
            else state="up to date"
            fi
        fi
        printf '%-12s %-42s %s\n' "$name" "${PKG_VERSION[$name]}" "$state"
    done
}

cmd_verify() { "$BASH" "$ROOT_DIR/scripts/verify.sh" "$DIST_DIR"; }

cmd_clean() {
    rm -rf -- "$SRC_DIR" "$BUILD_DIR" "$STAGE_DIR" "$LOG_DIR" "$WORK_DIR/ffmpeg" "$WORK_DIR/bootstrap-src"
    ok "cleaned"
}

cmd_distclean() {
    rm -rf -- "$SRC_DIR" "$BUILD_DIR" "$STAGE_DIR" "$LOG_DIR" "$WORK_DIR/ffmpeg" \
        "$PREFIX" "$TOOLS_DIR" "$HOST_BIN_DIR" "$STATE_DIR" "$DIST_DIR" \
        "$WORK_DIR/bootstrap" "$WORK_DIR/bootstrap-src"
    ok "removed all generated files (downloads kept in $DOWNLOAD_DIR)"
}

main() {
    local args=() force=0
    source "$ROOT_DIR/config/build.conf"
    source "$ROOT_DIR/config/packages.conf"
    while (($#)); do
        case $1 in
            -j | --jobs) JOBS=${2:?--jobs needs a value}; shift ;;
            -j*) JOBS=${1#-j} ;;
            --jobs=*) JOBS=${1#*=} ;;
            -f | --force) force=1 ;;
            -v | --verbose) VERBOSE=1 ;;
            -h | --help) usage; exit 0 ;;
            -*) usage >&2; die "unknown option $1" ;;
            *) args+=("$1") ;;
        esac
        shift
    done

    [[ $JOBS =~ ^[1-9][0-9]*$ ]] || die "invalid job count: $JOBS"
    setup_build_env
    require_commands "${HOST_TOOLS[@]}"
    init_host_tools_versions

    local cmd=${args[0]:-all}
    local rest=("${args[@]:1}")
    ((force)) && FORCE_PKGS=("${rest[@]}")

    case $cmd in
        all)
            ((${#rest[@]} == 0)) || die "'all' takes no package names"
            build_package ffmpeg
            cmd_verify
            ;;
        build)
            ((${#rest[@]})) || die "'build' needs at least one package name"
            local p
            for p in "${rest[@]}"; do build_package "$p"; done
            ;;
        fetch) cmd_fetch "${rest[@]}" ;;
        verify) cmd_verify ;;
        list) cmd_list ;;
        clean) cmd_clean ;;
        distclean) cmd_distclean ;;
        *) usage >&2; die "unknown command '$cmd'" ;;
    esac
}

main "$@"
