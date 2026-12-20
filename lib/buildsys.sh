# shellcheck shell=bash
# Build-system helpers used by recipes.
#
# Recipes run in a subshell with the working directory set to $SRC and these
# variables defined:
#   NAME VERSION     package name and version from config/packages.conf
#   SRC              fresh copy of the package source
#   BUILD            empty out-of-tree build directory
#   STAGE            DESTDIR for `make install`; only files below
#                    $STAGE$INSTALL_PREFIX are merged into the real prefix
#   INSTALL_PREFIX   $PREFIX for libraries, $TOOLS_DIR for build tools,
#                    $DIST_DIR for FFmpeg
#   JOBS             parallel jobs
# Every helper installs into $STAGE, never directly into a prefix.

# Shared static-library defaults for each build system. Optional features of
# individual packages are switched off explicitly in their recipes so that no
# build system "discovers" an unwanted host library.

# configure + make + make install for autotools-style packages.
# Runs out of tree in $BUILD unless CONFIGURE_IN_TREE=1.
configure_make() {
    local dir=$BUILD
    [[ ${CONFIGURE_IN_TREE:-0} == 1 ]] && dir=$SRC
    (
        cd "$dir"
        "$SRC/configure" --prefix="$INSTALL_PREFIX" "$@"
        make -j"$JOBS"
        make DESTDIR="$STAGE" install
    )
}

# Autotools library: static only, position independent.
autotools_build() {
    configure_make --libdir="$INSTALL_PREFIX/lib" \
        --enable-static --disable-shared --with-pic \
        --disable-dependency-tracking "$@"
}

# CMake library. Source directory may be overridden with CMAKE_SOURCE_DIR.
cmake_build() {
    # Third-party package prefixes (macOS: Homebrew, ...) as one CMake list.
    local ignore
    ignore=$(IFS=';' && printf '%s' "${FOREIGN_PREFIXES[*]}")
    cmake -S "${CMAKE_SOURCE_DIR:-$SRC}" -B "$BUILD" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_PREFIX_PATH="$PREFIX" \
        -DCMAKE_FIND_USE_PACKAGE_REGISTRY=OFF \
        -DCMAKE_FIND_USE_SYSTEM_PACKAGE_REGISTRY=OFF \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED_LIBS=OFF \
        -DCMAKE_IGNORE_PREFIX_PATH="$ignore" \
        "$@"
    cmake --build "$BUILD" --parallel "$JOBS"
    DESTDIR="$STAGE" cmake --install "$BUILD"
}

# Meson library. --wrap-mode=nofallback forbids meson from silently building or
# downloading bundled subprojects instead of using the libraries in $PREFIX.
meson_build() {
    meson setup "$BUILD" "$SRC" \
        --prefix="$INSTALL_PREFIX" \
        --libdir=lib \
        --buildtype=release \
        --default-library=static \
        --wrap-mode=nofallback \
        -Dprefer_static=true \
        "$@"
    meson compile -C "$BUILD" -j "$JOBS"
    DESTDIR="$STAGE" meson install -C "$BUILD" --no-rebuild --quiet
}

# Path of the staged copy of the install prefix (for recipes that install
# files by hand).
staged_prefix() { printf '%s%s' "$STAGE" "$INSTALL_PREFIX"; }

# install_file <mode> <source> <destination>
# Like `install -Dm<mode>`, but implemented with cp+chmod: install(1) uses
# fchmod() on the open file, which fails on some virtualised/network
# filesystems (observed on Docker Desktop bind mounts).
install_file() {
    mkdir -p -- "$(dirname -- "$3")"
    cp -- "$2" "$3"
    chmod "$1" "$3"
}

# Edit a staged pkg-config file in place: pc_edit <pc-name> <sed-script>.
# Used where upstream .pc files are wrong for static linking.
pc_edit() {
    local pc
    pc=$(staged_prefix)/lib/pkgconfig/$1.pc
    [[ -f $pc ]] || die "pc_edit: $pc not found"
    sed_inplace "$pc" -e "$2"
}

# Add a Libs.private line to a staged pkg-config file:
# pc_add_libs_private <pc-name> <flags...>
pc_add_libs_private() {
    local name=$1 pc line
    shift
    pc=$(staged_prefix)/lib/pkgconfig/$name.pc
    [[ -f $pc ]] || die "pc_add_libs_private: $pc not found"
    if grep -q '^Libs.private:' "$pc"; then
        line=$(grep '^Libs.private:' "$pc")
        sed_inplace "$pc" -e '/^Libs.private:/d'
    else
        line='Libs.private:'
    fi
    printf '%s %s\n' "$line" "$*" >>"$pc"
}
