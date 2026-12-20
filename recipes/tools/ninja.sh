# Ninja — build tool used by meson and CMake (CMAKE_GENERATOR=Ninja). Bootstrapped
# with its Python configure script, so it needs nothing but a C++ compiler.
build() {
    python3 configure.py --bootstrap
    install_file 755 ninja "$(staged_prefix)/bin/ninja"
}
