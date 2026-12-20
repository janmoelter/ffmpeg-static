# shellcheck shell=bash
# Hermetic build environment: every build system must discover libraries in
# $PREFIX only, and build tools in $TOOLS_DIR before the host's.

setup_build_env() {
    export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH

    # Drop variables that could make compilers or build systems pick up host or
    # user-specific libraries behind our back.
    unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH LD_LIBRARY_PATH \
        LD_RUN_PATH PKG_CONFIG_PATH PKG_CONFIG_SYSROOT_DIR ACLOCAL_PATH \
        CMAKE_INCLUDE_PATH CMAKE_LIBRARY_PATH CMAKE_FRAMEWORK_PATH CMAKE_TOOLCHAIN_FILE \
        MESON_CROSS_FILE MAKEFLAGS MFLAGS \
        DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH DYLD_FRAMEWORK_PATH

    # PATH: the pinned build tools come first.
    mkdir -p "$TOOLS_DIR/bin"
    if [[ $HOST_OS == macos ]]; then
        # Only the system directories (including the Xcode /usr/bin shims) and
        # the explicitly allowed host tools (HOST_PATH_TOOLS, linked into
        # $HOST_BIN_DIR). Homebrew, MacPorts and /usr/local stay out of the build.
        local tool path
        fresh_dir "$HOST_BIN_DIR"
        for tool in "${HOST_PATH_TOOLS[@]}"; do
            path=$(command -v "$tool") || die "required host command not found: $tool (see README, Prerequisites)"
            ln -s "$path" "$HOST_BIN_DIR/$tool"
        done
        PATH=$TOOLS_DIR/bin:$HOST_BIN_DIR:/usr/bin:/bin:/usr/sbin:/sbin
        export MACOSX_DEPLOYMENT_TARGET
    else
        PATH=$TOOLS_DIR/bin:$PATH
    fi
    export PATH
    hash -r

    # pkg-config: PKG_CONFIG_LIBDIR *replaces* the default search path, so .pc
    # files of system packages (/usr/lib/*/pkgconfig) are never seen.
    export PKG_CONFIG=pkg-config
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig"

    # CMake: search $PREFIX before any system location.
    export CMAKE_PREFIX_PATH="$PREFIX"
    export CMAKE_GENERATOR=Ninja

    # Compiler flags. -I/-L make the prefix win over /usr/include and /usr/lib for
    # build systems that do not use pkg-config.
    export CC CXX
    # -ffile-prefix-map strips the build directory from __FILE__ strings and debug
    # info, so the libraries do not depend on where WORK_DIR is located.
    export CFLAGS="$OPT_CFLAGS -ffile-prefix-map=$WORK_DIR/="
    export CXXFLAGS="$CFLAGS"
    export CPPFLAGS="-I$PREFIX/include"
    export LDFLAGS="-L$PREFIX/lib"
}
