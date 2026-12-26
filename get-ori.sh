#!/bin/sh
# Fetches ORI's C++ modem and VHDL modem at the versions tested here, and patches and builds the C++ modem, all in build/.
set -e
cd "$(dirname "$0")"; mkdir -p build; cd build
get() { [ -d "$1" ] || { git clone -q "https://github.com/OpenResearchInstitute/$1.git" && git -C "$1" checkout -q "$2"; }; }
get pluto_msk 5774691
get opv-cxx-demod f12fddfb7f136cbedb91ff2a8993c6574912bfc2
cd opv-cxx-demod
if git diff --quiet; then git apply ../../patches/opv-cxx-demod-live-coherent.patch; else echo "opv-cxx-demod already patched"; fi
make
