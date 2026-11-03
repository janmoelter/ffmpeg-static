# Fontconfig — font discovery (FFmpeg --enable-fontconfig, libass).
#
# Built with the autotools configure script shipped in the release tarball:
# fontconfig's meson build requires meson >= 1.11, newer than Debian stable
# provides. gperf (host tool) generates its object hash table.
#
# sysconfdir/localstatedir point at the standard system locations (/etc/fonts,
# /var/cache/fontconfig) instead of the build prefix, so the static ffmpeg uses
# the host's font configuration on whichever machine it runs. Files that would
# be installed there end up in the stage directory only and are not merged
# (see merge_stage in build.sh), so no root privileges are needed.
depends=(freetype expat)
build() {
    autotools_build \
        --sysconfdir=/etc \
        --localstatedir=/var \
        --disable-docs \
        --disable-nls \
        --disable-cache-build \
        --disable-iconv
}
