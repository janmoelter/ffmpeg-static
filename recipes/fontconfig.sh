# Fontconfig — font discovery (FFmpeg --enable-fontconfig, libass).
#
# Built with the autotools configure script shipped in the release tarball.
# gperf (a pinned build tool) generates its object hash table.
#
# sysconfdir/localstatedir point at the standard system locations (/etc/fonts,
# /var/cache/fontconfig) instead of the build prefix, so the static ffmpeg uses
# the host's font configuration on whichever machine it runs. Files that would
# be installed there end up in the stage directory only and are not merged
# (see merge_stage in build.sh), so no root privileges are needed.
#
# macOS has no /etc/fonts/fonts.conf. Fontconfig then reports "Cannot load
# default config file" and falls back to its built-in default font directories,
# which configure sets to the macOS font folders on Darwin. The generated
# fonts.conf (same folders, plus a user cache directory) is kept in the prefix
# and shipped as dist/etc/fonts/fonts.conf for use with FONTCONFIG_FILE.
depends=(freetype expat)
build() {
    autotools_build \
        --sysconfdir=/etc \
        --localstatedir=/var \
        --disable-docs \
        --disable-nls \
        --disable-cache-build \
        --disable-iconv
    if [[ $HOST_OS == macos ]]; then
        install_file 644 "$STAGE/etc/fonts/fonts.conf" "$(staged_prefix)/share/fontconfig/fonts.conf"
    fi
}
