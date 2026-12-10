#!/usr/bin/env bash
set -euo pipefail
cd /workspace
ROOT=$PWD
SRC=$ROOT/.r30-work/linux
OUT=$ROOT/.r30-work/out
STAGE=$ROOT/.r30-work/stage
ART=$ROOT/r30-artifacts
COMMIT=9e4514751f87a2f2034c6707396794a74337866c
mkdir -p "$ART" "$SRC" "$OUT" "$STAGE" "$ROOT/.ccache-r30"
exec > >(tee "$ART/build.log") 2>&1
apk add --no-cache bash build-base clang llvm lld ccache git curl \
    flex bison bc perl python3 elfutils-dev openssl openssl-dev \
    pahole cpio rsync xz zstd zstd-dev kmod coreutils diffutils findutils linux-headers
openssl version
clang --version
ld.lld --version
pahole --version
apk info -vv > "$ART/toolchain-packages.txt"
clang --version | grep -Eq 'clang version 23\.'
echo '0abb1dfe838e526d39bab8282110e5a76ef94232567b988133e71a87bd7cd406  mako-r30/R23-original.config' | sha256sum -c -
curl -fL --retry 3 "https://codeload.github.com/apq8064-mainline/linux/tar.gz/$COMMIT" -o "$ROOT/.r30-work/source.tar.gz"
tar -xzf "$ROOT/.r30-work/source.tar.gz" -C "$SRC" --strip-components=1
printf '%s\n' "$COMMIT" > "$ART/source-commit.txt"
python3 "$ROOT/mako-r30/patch-usb.py" "$SRC/drivers/usb/chipidea/ci_hdrc_msm.c"
export ARCH=arm LLVM=1 KBUILD_BUILD_USER=project-mako KBUILD_BUILD_HOST=R30
export CCACHE_DIR="$ROOT/.ccache-r30"
export CCACHE_COMPILERCHECK=content
ccache --max-size=2G
cp mako-r30/R23-original.config "$OUT/.config"
"$SRC/scripts/config" --file "$OUT/.config" --set-str LOCALVERSION "-postmarketos-qcom-apq8064-R30" --disable LOCALVERSION_AUTO
make -C "$SRC" O="$OUT" CC="ccache clang" olddefconfig
cp "$OUT/.config" "$ART/resolved.config"
python3 "$SRC/scripts/diffconfig" mako-r30/R23-original.config "$OUT/.config" | tee "$ART/config-diff.txt"
python3 - "$OUT/.config" <<'PY'
import sys
from pathlib import Path
def read(p):
    return dict(line.split("=",1) for line in Path(p).read_text().splitlines() if line.startswith("CONFIG_") and "=" in line)
a,b=read("mako-r30/R23-original.config"),read(sys.argv[1])
critical=("ARCH_QCOM ARM_APPENDED_DTB ARM_ATAG_DTB_COMPAT BLK_DEV_INITRD VFP NEON HIGHMEM SMP MODULES MODVERSIONS MMC MMC_ARMMMCI EXT4_FS USB_GADGET USB_CHIPIDEA USB_CHIPIDEA_MSM USB_CHIPIDEA_UDC USB_CONFIGFS USB_CONFIGFS_ACM USB_F_ACM USB_U_SERIAL USB_LIBCOMPOSITE DRM_MSM DRM_MSM_MDP4 DRM_MSM_DSI DRM_MSM_DSI_28NM_8960_PHY PSTORE PSTORE_RAM CFI CFI_ICALL_NORMALIZE_INTEGERS DEBUG_INFO_BTF DEBUG_INFO_BTF_MODULES").split()
bad=[]
for k in critical:
    key="CONFIG_"+k
    x,y=a.get(key,"n"),b.get(key,"n")
    print(f"{key}: {x} -> {y}")
    if x!=y: bad.append(key)
if bad: raise SystemExit("Critical configuration changed: "+", ".join(bad))
PY
release=$(make -s -C "$SRC" O="$OUT" CC="ccache clang" kernelrelease)
[[ "$release" == 7.2*R30 ]]
printf '%s\n' "$release" > "$ART/kernelrelease.txt"
df -h "$ROOT"
make -C "$SRC" O="$OUT" CC="ccache clang" -j"$(nproc)" zImage modules
test -s "$OUT/arch/arm/boot/zImage"
test -s "$OUT/Module.symvers"
llvm-strings "$OUT/vmlinux" > "$ROOT/.r30-work/vmlinux-strings.txt"
grep -F 'R30: USB clock and reset sequence completed' "$ROOT/.r30-work/vmlinux-strings.txt"
make -C "$SRC" O="$OUT" CC="ccache clang" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
find "$STAGE/lib/modules" -maxdepth 2 -type l \( -name build -o -name source \) -delete
for mod in libcomposite usb_f_acm u_serial; do
    find "$STAGE" -type f \( -name "$mod.ko" -o -name "$mod.ko.zst" -o -name "$mod.ko.xz" -o -name "$mod.ko.gz" \) | tee "$ART/$mod-path.txt"
    test -s "$ART/$mod-path.txt"
done
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/Module.symvers" "$ART/Module.symvers"
tar -C "$STAGE" -czf "$ART/modules.tar.gz" .
ccache --show-stats > "$ART/ccache.txt"
(cd "$ART"; sha256sum zImage modules.tar.gz resolved.config Module.symvers > SHA256SUMS)
echo "R30 BUILD COMPLETE"
