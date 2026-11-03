# LAME — MP3 encoder. FFmpeg links it with plain -lmp3lame (no pkg-config file).
# Since LAME 4.0 the mpg123 decoder is external (libmpg123); FFmpeg only uses the
# encoder, so decoding support is disabled instead of adding another library.
build() {
    autotools_build \
        --disable-frontend \
        --disable-decoder \
        --disable-gtktest \
        --disable-mp3x \
        --disable-mp3rtp
}
