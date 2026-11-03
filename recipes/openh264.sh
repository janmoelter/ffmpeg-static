# OpenH264 — Cisco's H.264 encoder/decoder (C++).
build() {
    meson_build -Dtests=disabled
    # The meson-generated openh264.pc omits the C++ runtime, which a static link
    # (FFmpeg's C linker driver) needs.
    pc_edit openh264 '/^Libs:/a Libs.private: -lstdc++'
}
