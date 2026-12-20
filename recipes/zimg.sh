# zimg — image scaling/colourspace library (FFmpeg "zscale" filter; C++).
# The release tarball is a plain git export without a generated configure
# script, hence autoreconf (autotools are part of the pinned build tools).
#
# zimg.pc names the C++ runtime for static linking; it defaults to -lstdc++,
# which doesn't exist on macOS, so STL_LIBS names the platform's runtime.
build() {
    autoreconf -fi
    STL_LIBS="-l$CXX_RUNTIME" autotools_build --disable-testapp --disable-example --disable-unit-test
}
