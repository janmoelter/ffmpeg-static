# libbluray — Blu-ray disc access (FFmpeg "bluray" protocol).
#
# * BD-J (Java menus) is disabled: it needs a JDK/ant at build time and a JVM
#   loaded at run time, which is incompatible with a static binary.
# * fontconfig/freetype are only used for BD-J text rendering -> disabled.
# * libxml2 is used for disc metadata (title names) and is already in the prefix.
# * Decryption libraries (libaacs, libbdplus) are dlopen()ed at run time by
#   libbluray; a fully static binary cannot load them, so only unencrypted discs
#   are supported (see README, Limitations).
depends=(libudfread libxml2)
build() {
    meson_build \
        -Dbdj_jar=disabled \
        -Dfontconfig=disabled \
        -Dfreetype=disabled \
        -Dlibxml2=enabled \
        -Dembed_udfread=false \
        -Denable_tools=false \
        -Denable_examples=false \
        -Denable_docs=false
}
