#!/usr/bin/env bash
# lk2nd 23.1 for the Nexus 5, built the way Nura's lk2nd package builds its
# lg-hammerhead variant. Started by the stock bootloader (fastboot boot), it
# starts our kernel with a correct device tree, and gives fastboot again.
# Needs build-base too: its mkheader tool is built for the host first.
set -euo pipefail
cd /workspace
VER=23.1
SUM=0e1b9a2444445e3e248f25bdd2b4e73b8adfa322fe7fc06681e8f89bb9c26f3a6196ec4df008b3230259a98d561097dbe8004193b25092fc165a3ea61bb9d316
ART=/workspace/lk2nd-artifacts
W=/workspace/.lk2nd-work
mkdir -p "$ART" "$W"
exec > >(tee "$ART/build.log") 2>&1
apk add --no-cache bash build-base curl dtc dtc-dev gcc-arm-none-eabi python3 \
    py3-asn1-modules py3-libfdt py3-pycryptodome
arm-none-eabi-gcc --version | head -1
curl -fsSL -o "$W/lk2nd-$VER.tar.gz" "https://github.com/msm8916-mainline/lk2nd/archive/refs/tags/$VER.tar.gz"
echo "$SUM  $W/lk2nd-$VER.tar.gz" | sha512sum -c -
tar -C "$W" -xzf "$W/lk2nd-$VER.tar.gz"
cd "$W/lk2nd-$VER"
env -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u CROSS_COMPILE -u CC -u CXX \
    make LK2ND_VERSION="$VER-projectnexus" TOOLCHAIN_PREFIX=arm-none-eabi- \
    BOOTLOADER_OUT=lg-hammerhead LK2ND_QCDTBS="" -j"$(nproc)" lk2nd-msm8974
cp lg-hammerhead/build-lk2nd-msm8974/lk2nd.img "$ART/lk2nd-hammerhead.img"
(cd "$ART"; sha256sum lk2nd-hammerhead.img > SHA256SUMS)
echo "lk2nd $VER BUILD COMPLETE"
