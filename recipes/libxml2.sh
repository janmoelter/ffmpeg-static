# libxml2 — required by FFmpeg (--enable-libxml2, DASH demuxer/IMF) and used by
# libbluray for disc metadata. Everything that would pull in further libraries
# (zlib, ICU, readline, Python) or dlopen() at run time is disabled; iconv is
# provided by the C library (glibc; on macOS, the system libiconv).
#
# macOS: libiconv is a dynamic system library (libiconv.tbd in the SDK), and
# meson's iconv lookup accepts only a static libiconv.a while prefer_static is
# on. libxml2 has no dependencies in the prefix, so prefer_static is turned off
# for it (meson uses the last -D given); the library itself is still static.
build() {
    local platform=()
    if [[ $HOST_OS == macos ]]; then platform=(-Dprefer_static=false); fi
    meson_build \
        -Diconv=enabled \
        -Dicu=disabled \
        -Dzlib=disabled \
        -Dpython=disabled \
        -Dreadline=disabled \
        -Dhistory=disabled \
        -Dmodules=disabled \
        -Dhttp=disabled \
        -Ddocs=disabled \
        "${platform[@]}"
}
