# libvorbis — Vorbis audio codec.
#
# On Darwin, configure adds the obsolete -force_cpusubtype_ALL to CFLAGS, which
# Apple's arm64 toolchain rejects; it is removed from the fresh source copy.
depends=(libogg)
build() {
    if [[ $HOST_OS == macos ]]; then
        sed_inplace configure -e 's/ -force_cpusubtype_ALL//g'
    fi
    autotools_build --disable-docs --disable-examples --disable-oggtest
}
