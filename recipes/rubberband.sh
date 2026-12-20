# Rubber Band — time-stretching/pitch-shifting (FFmpeg "rubberband" filter; GPL).
#
# Its built-in FFT and resampler are used, so neither FFTW nor libsamplerate are
# needed. Plugins (LADSPA/LV2/Vamp), JNI and the command-line tool (libsndfile)
# are disabled.
#
# src/common/mathmisc.{h,cpp} use size_t without including a header that
# declares it. libstdc++ happens to provide it transitively; libc++ (macOS)
# doesn't, so <stddef.h> is added to mathmisc.h (on all platforms; harmless).
build() {
    local header=src/common/mathmisc.h
    { printf '#include <stddef.h> /* size_t; added by recipes/rubberband.sh */\n'; cat "$header"; } >"$header.tmp"
    cat "$header.tmp" >"$header"
    rm -f -- "$header.tmp"

    meson_build \
        -Dfft=builtin \
        -Dresampler=builtin \
        -Djni=disabled \
        -Dladspa=disabled \
        -Dlv2=disabled \
        -Dvamp=disabled \
        -Dcmdline=disabled \
        -Dtests=disabled
    # rubberband.pc declares no private libraries; a static link needs the C++
    # runtime and libm.
    pc_add_libs_private rubberband "-l$CXX_RUNTIME" -lm
}
