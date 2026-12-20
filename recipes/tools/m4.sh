# GNU M4 — macro processor, required by autoconf. (macOS ships m4 1.4.6, older
# than autoconf accepts.)
build() {
    configure_make --disable-nls
}
