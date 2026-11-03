# GNU FriBidi — Unicode bidirectional algorithm, required by libass.
build() {
    meson_build -Ddocs=false -Dbin=false -Dtests=false
}
