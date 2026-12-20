# Meson — installed as a single-file Python zipapp (needs Python >= 3.10 at run time).
build() {
    python3 packaging/create_zipapp.py --outfile meson --interpreter '/usr/bin/env python3' --compress
    install_file 755 meson "$(staged_prefix)/bin/meson"
}
