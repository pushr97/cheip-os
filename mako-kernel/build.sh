#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/.mako-build"
ART="$ROOT/mako-artifacts"
SRC="$WORK/linux-7.3"
BUILD="$WORK/target"
BASE="$WORK/baseline"
STAGE="$WORK/modules"
DTB=qcom/qcom-apq8064-lg-nexus4-mako.dtb
mkdir -p "$WORK" "$ART" "$BUILD" "$BASE" "$STAGE"
cd "$WORK"
curl --fail --location --retry 3 -o linux-7.3.tar.xz https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.tar.xz
curl --fail --location --retry 3 -o patch-7.3.8.patch.xz https://cdn.kernel.org/pub/linux/kernel/v7.x/patch-7.3.8.xz
sha512sum -c "$ROOT/mako-kernel/sources.sha512"
# Fresh GitHub-hosted runner; reject accidental reuse of a patched tree.
test ! -e "$SRC"
tar -xf linux-7.3.tar.xz
xz -dc patch-7.3.8.patch.xz | patch --batch --forward -d "$SRC" -p1
dts_dir="$SRC/arch/arm/boot/dts/qcom"
cp "$ROOT/mako-kernel/mako-usb.dtsi" "$dts_dir/"
echo '#include "mako-usb.dtsi"' >> "$dts_dir/qcom-apq8064-lg-nexus4-mako.dts"
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
export KBUILD_BUILD_USER=project-mako KBUILD_BUILD_HOST=ci
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.cache/ccache}"
export CCACHE_BASEDIR="$ROOT"
export CCACHE_COMPILERCHECK=content
ccache --max-size=2G
# Materialize both configurations before compiling.
cp "$ROOT/mako-kernel/alpine-original.config" "$BASE/.config"
cp "$ROOT/mako-kernel/mako.config" "$BUILD/.config"
# BTF/latent-entropy are not required for the initial boot; the same toolchain
# resolves both configs so that the comparison is meaningful.
make -C "$SRC" O="$BASE" olddefconfig
make -C "$SRC" O="$BUILD" olddefconfig
cp "$BASE/.config" "$ART/alpine-resolved.config"
cp "$BUILD/.config" "$ART/mako-resolved.config"
python3 "$SRC/scripts/diffconfig" "$BASE/.config" "$BUILD/.config" > "$ART/config-diff.txt"
python3 - "$BASE/.config" "$BUILD/.config" <<'PYCONFIG' | tee "$ART/config-report.txt"
import sys
from pathlib import Path
def read(p):
    return dict(line.split("=", 1) for line in Path(p).read_text().splitlines() if line.startswith("CONFIG_") and "=" in line)
base, target = map(read, sys.argv[1:])
for name, data in [("Alpine resolved", base), ("Mako resolved", target)]:
    print(name, "built-in:", sum(v=="y" for v in data.values()), "modules:", sum(v=="m" for v in data.values()))
required = {
    "VFP":"y", "VFPv3":"y", "NEON":"y", "VMSPLIT_3G":"y", "HIGHMEM":"y",
    "ARCH_QCOM":"y", "ARCH_QCOM_RESERVE_SMEM":"y", "ARM_APPENDED_DTB":"y", "ARM_ATAG_DTB_COMPAT":"y",
    "BLK_DEV_INITRD":"y", "MODULES":"y", "DEVTMPFS":"y",
    "MMC":"y", "MMC_ARMMMCI":"y", "PINCTRL_APQ8064":"y", "EXT4_FS":"y",
    "USB_GADGET":"y", "USB_CHIPIDEA":"y", "USB_CHIPIDEA_UDC":"y",
    "USB_CONFIGFS":"y", "USB_CONFIGFS_ECM":"y", "USB_CONFIGFS_ACM":"y", "DRM_MSM":"m",
    "CGROUPS":"y", "NAMESPACES":"y", "ANDROID_BINDER_IPC":"y",
    "PSTORE_RAM":"y", "PSTORE_CONSOLE":"y",
}
bad = []
for k, want in required.items():
    got = target.get("CONFIG_"+k, "n/absent")
    print(f"{k}: {got} (expected {want})")
    if got != want:
        bad.append(k)
if bad:
    raise SystemExit("Required Kconfig values not retained: " + ", ".join(bad))
PYCONFIG
# Individual DTB target rather than compiling all ARM device trees.
make -C "$SRC" O="$BUILD" -j"$(nproc)" CC="ccache ${CROSS_COMPILE}gcc" zImage modules "$DTB"
make -C "$SRC" O="$BUILD" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
find "$STAGE/lib/modules" -maxdepth 2 -type l \( -name build -o -name source \) -delete
cp "$BUILD/arch/arm/boot/zImage" "$ART/zImage"
cp "$BUILD/arch/arm/boot/dts/$DTB" "$ART/mako.dtb"
cat "$ART/zImage" "$ART/mako.dtb" > "$ART/zImage-dtb"
make -s -C "$SRC" O="$BUILD" kernelrelease > "$ART/kernelrelease.txt"
tar -C "$STAGE" -czf "$ART/modules.tar.gz" .
ccache --show-stats > "$ART/ccache.txt"
(cd "$ART"; sha256sum zImage mako.dtb zImage-dtb modules.tar.gz > SHA256SUMS)
