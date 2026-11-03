# shellcheck shell=bash
# Hermetic build environment: every build system must discover libraries in
# $PREFIX only. Build tools come from the host PATH.

setup_build_env() {
    export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH

    # Drop variables that could make compilers or build systems pick up host or
    # user-specific libraries behind our back.
    unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH LD_LIBRARY_PATH \
        LD_RUN_PATH PKG_CONFIG_PATH PKG_CONFIG_SYSROOT_DIR ACLOCAL_PATH \
        CMAKE_INCLUDE_PATH CMAKE_LIBRARY_PATH CMAKE_FRAMEWORK_PATH CMAKE_TOOLCHAIN_FILE \
        MESON_CROSS_FILE MAKEFLAGS MFLAGS

    # pkg-config: PKG_CONFIG_LIBDIR *replaces* the default search path, so .pc
    # files of system packages (/usr/lib/*/pkgconfig) are never seen.
    export PKG_CONFIG=pkg-config
    export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig"

    # CMake: search $PREFIX before any system location.
    export CMAKE_PREFIX_PATH="$PREFIX"
    export CMAKE_GENERATOR=Ninja

    # Compiler flags. -I/-L make the prefix win over /usr/include and /usr/lib for
    # build systems that do not use pkg-config.
    export CC="${CC:-gcc}" CXX="${CXX:-g++}"
    # -ffile-prefix-map strips the build directory from __FILE__ strings and debug
    # info, so the libraries do not depend on where WORK_DIR is located.
    export CFLAGS="$OPT_CFLAGS -ffile-prefix-map=$WORK_DIR/="
    export CXXFLAGS="$CFLAGS"
    export CPPFLAGS="-I$PREFIX/include"
    export LDFLAGS="-L$PREFIX/lib"
}
