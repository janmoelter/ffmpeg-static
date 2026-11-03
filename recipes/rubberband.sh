# Rubber Band — time-stretching/pitch-shifting (FFmpeg "rubberband" filter; GPL).
#
# Its built-in FFT and resampler are used, so neither FFTW nor libsamplerate are
# needed. Plugins (LADSPA/LV2/Vamp), JNI and the command-line tool (libsndfile)
# are disabled.
build() {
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
    pc_edit rubberband '/^Libs:/a Libs.private: -lstdc++ -lm'
}
