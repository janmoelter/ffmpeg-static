# Speex — speech codec. Only the codec library; the speexenc/speexdec tools
# (which would need libogg and speexdsp) are not built.
build() {
    autotools_build --disable-binaries
}
