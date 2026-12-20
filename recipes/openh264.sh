# OpenH264 — Cisco's H.264 encoder/decoder (C++).
build() {
    meson_build -Dtests=disabled
    # The meson-generated openh264.pc omits the C++ runtime (libstdc++ on Linux,
    # libc++ on macOS), which a static link (FFmpeg's C linker driver) needs.
    pc_add_libs_private openh264 "-l$CXX_RUNTIME"
}
