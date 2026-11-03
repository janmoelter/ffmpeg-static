# zimg — image scaling/colourspace library (FFmpeg "zscale" filter; C++).
# The release tarball is a plain git export without a generated configure
# script, hence autoreconf (autotools are part of the pinned build tools).
build() {
    autoreconf -fi
    autotools_build --disable-testapp --disable-example --disable-unit-test
}
