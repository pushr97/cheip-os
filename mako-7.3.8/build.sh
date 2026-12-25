#!/usr/bin/env bash
# ProjectMako K1+: Linux 7.3.8 stable + mako patch series, built like R30
# (Alpine edge, clang/LLVM 23, R23 postmarketOS config).
set -euo pipefail
cd /workspace
ROOT=$PWD
HERE=$ROOT/mako-7.3.8
SRC=$ROOT/.k1-work/linux
OUT=$ROOT/.k1-work/out
STAGE=$ROOT/.k1-work/stage
ART=$ROOT/k1-artifacts
TAG=v7.3.8
COMMIT=5c986616994475d0e5f56f22dfddd2fadcd2c07b
REV=K112
mkdir -p "$ART" "$OUT" "$STAGE" "$ROOT/.ccache-k1"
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
echo '0abb1dfe838e526d39bab8282110e5a76ef94232567b988133e71a87bd7cd406  mako-7.3.8/R23-original.config' | sha256sum -c -

# Upstream stable tree, pinned by commit hash.
git clone --depth=1 --branch "$TAG" \
    https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$SRC"
[[ "$(git -C "$SRC" rev-parse HEAD)" == "$COMMIT" ]]
printf '%s %s\n' "$TAG" "$COMMIT" > "$ART/source-commit.txt"

# Mako patch series (exported with git format-patch v7.3.8..mako-7.3.8).
git -C "$SRC" -c user.name=project-mako -c user.email=project-mako@localhost \
    am --quiet "$HERE"/patches/*.patch
git -C "$SRC" log --oneline "$COMMIT"..HEAD | tee "$ART/patches-applied.txt"
[[ "$(wc -l < "$ART/patches-applied.txt")" == "$(ls "$HERE"/patches/*.patch | wc -l)" ]]

export ARCH=arm LLVM=1 KBUILD_BUILD_USER=project-mako KBUILD_BUILD_HOST=$REV
# The tree is a git clone with the series on top of the tag: without this,
# scripts/setlocalversion appends "+" to the release (7.3.8-...-K1+).
export LOCALVERSION=
export CCACHE_DIR="$ROOT/.ccache-k1"
export CCACHE_COMPILERCHECK=content
ccache --max-size=2G
cp "$HERE/R23-original.config" "$OUT/.config"
"$SRC/scripts/config" --file "$OUT/.config" \
    --set-str LOCALVERSION "-postmarketos-qcom-apq8064-$REV" --disable LOCALVERSION_AUTO \
    --module DRM_PANEL_LGIT_MAKO --module BACKLIGHT_MAKO_LM3530 --module HW_RANDOM_QCOM \
    --enable QCOM_PM8XXX_XOADC --enable SENSORS_IIO_HWMON --enable CHARGER_QCOM_PM8921 \
    --module BT_QCOMSMD --module BT_RFCOMM --enable BT_RFCOMM_TTY \
    --module BT_BNEP --enable BT_BNEP_MC_FILTER --enable BT_BNEP_PROTO_FILTER \
    --enable CRYPTO_CMAC \
    --module SLIMBUS --module SLIM_QCOM_CTRL --module SND_SOC_WCD9310 \
    --module SND_SOC_APQ8064 --module SND_SOC_TPA2028D1 \
    --enable WATCHDOG_SYSFS \
    --module QCOM_SPM --module ARM_QCOM_SPM_CPUIDLE \
    --module PWM_CLK --module INPUT_PWM_VIBRA \
    --module KRAITCC --module QCOM_KRAIT_MUX_DUMP \
    --module VIDEO_LM3560 --module NEXUS_CAMERA_PROVA \
    --enable V4L_PLATFORM_DRIVERS --module VIDEO_QCOM_CAMSS --module VIDEO_IMX111 --module VIDEO_IMX119 --module VIDEO_DW9714 --module VIDEO_MSM8960_VIDC \
    --module NFC --module NFC_NCI --module NFC_BCM2079X \
    --module USB_WDM --module USB_NET_QMI_WWAN --module USB_SERIAL --module USB_SERIAL_QUALCOMM --module USB_SERIAL_OPTION
make -C "$SRC" O="$OUT" CC="ccache clang" olddefconfig
cp "$OUT/.config" "$ART/resolved.config"
python3 "$SRC/scripts/diffconfig" "$HERE/R23-original.config" "$OUT/.config" | tee "$ART/config-diff.txt"
python3 - "$HERE/R23-original.config" "$OUT/.config" <<'PY'
import sys
from pathlib import Path
def read(p):
    return dict(line.split("=",1) for line in Path(p).read_text().splitlines() if line.startswith("CONFIG_") and "=" in line)
a,b=read(sys.argv[1]),read(sys.argv[2])
critical=("ARCH_QCOM ARM_APPENDED_DTB ARM_ATAG_DTB_COMPAT BLK_DEV_INITRD VFP NEON HIGHMEM SMP MODULES MODVERSIONS MMC MMC_ARMMMCI EXT4_FS USB_GADGET USB_CHIPIDEA USB_CHIPIDEA_MSM USB_CHIPIDEA_UDC USB_CONFIGFS USB_CONFIGFS_ACM USB_F_ACM USB_U_SERIAL USB_LIBCOMPOSITE DRM_MSM DRM_MSM_MDP4 DRM_MSM_DSI DRM_MSM_DSI_28NM_8960_PHY PSTORE PSTORE_RAM CFI CFI_ICALL_NORMALIZE_INTEGERS DEBUG_INFO_BTF DEBUG_INFO_BTF_MODULES KPSS_XCC SYSCTL").split()
bad=[]
for k in critical:
    key="CONFIG_"+k
    x,y=a.get(key,"n"),b.get(key,"n")
    print(f"{key}: {x} -> {y}")
    if x!=y and k!="SYSCTL": bad.append(key)
for k in ("DRM_PANEL_LGIT_MAKO","BACKLIGHT_MAKO_LM3530"):
    v=b.get("CONFIG_"+k,"n"); print(f"CONFIG_{k}: {v}")
    if v!="m": bad.append("CONFIG_"+k)
# K29: krait-cc da modulo, caricato solo a mano durante le prove del CPUFreq
for k in ("BT_QCOMSMD","BT_RFCOMM","BT_BNEP","SLIMBUS","SLIM_QCOM_CTRL","SND_SOC_WCD9310","SND_SOC_APQ8064","SND_SOC_APQ8064_SLIM","SND_SOC_TPA2028D1","REGMAP_SLIMBUS","KRAITCC","VIDEO_LM3560","NEXUS_CAMERA_PROVA","VIDEO_QCOM_CAMSS","VIDEO_IMX111","VIDEO_IMX119","VIDEO_DW9714","VIDEO_MSM8960_VIDC","NFC","NFC_NCI","NFC_BCM2079X","USB_WDM","USB_NET_QMI_WWAN","USB_SERIAL_QUALCOMM","USB_SERIAL_OPTION"):
    v=b.get("CONFIG_"+k,"n"); print(f"CONFIG_{k}: {v}")
    if v!="m": bad.append("CONFIG_"+k)
for k in ("QCOM_PM8XXX_XOADC","SENSORS_IIO_HWMON","CHARGER_QCOM_PM8921","CRYPTO_CMAC","QCOM_WDT","WATCHDOG_SYSFS"):
    v=b.get("CONFIG_"+k,"n"); print(f"CONFIG_{k}: {v}")
    if v!="y": bad.append("CONFIG_"+k)
if b.get("CONFIG_SYSCTL")!="y": bad.append("CONFIG_SYSCTL")
if bad: raise SystemExit("Critical configuration changed: "+", ".join(bad))
PY
release=$(make -s -C "$SRC" O="$OUT" CC="ccache clang" kernelrelease)
[[ "$release" == 7.3.8*$REV ]]
printf '%s\n' "$release" > "$ART/kernelrelease.txt"
df -h "$ROOT"
make -C "$SRC" O="$OUT" CC="ccache clang" -j"$(nproc)" zImage modules qcom/qcom-apq8064-lg-nexus4-mako.dtb
test -s "$OUT/arch/arm/boot/zImage"
test -s "$OUT/Module.symvers"
test -s "$OUT/arch/arm/boot/dts/qcom/qcom-apq8064-lg-nexus4-mako.dtb"
llvm-strings "$OUT/vmlinux" > "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'R30: USB clock and reset sequence completed' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'started at probe, timeout' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'trickle at probe: %d mA below' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'USB input limit %d -> %d mA' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'extcon allocation' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'lit through LPG channel %u' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'Krait: WFI with bit 17 of the power control register cleared' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'CCADC: offset %d counts, 25 mV reference read as %d uV' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'LED supply source %u' "$ROOT/.k1-work/vmlinux-strings.txt"
grep -F 'charge limit: battery at %d%%, paused' "$ROOT/.k1-work/vmlinux-strings.txt"
"$OUT/scripts/dtc/dtc" -I dtb -O dts -q "$OUT/arch/arm/boot/dts/qcom/qcom-apq8064-lg-nexus4-mako.dtb" > "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'extcon = <' "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'qcom,lpg-channel' "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'pwm-vibrator' "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'pwms = <0x' "$ROOT/.k1-work/mako-dtb.dts" | grep -F ' 0x00 0x8719>'  # K31: periodo 34585 ns
grep -F 'qcom,krait-cc-v1' "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'qcom,led-source' "$ROOT/.k1-work/mako-dtb.dts"
grep -F 'opp-128000000' "$ROOT/.k1-work/mako-dtb.dts"
make -C "$SRC" O="$OUT" CC="ccache clang" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
find "$STAGE/lib/modules" -maxdepth 2 -type l \( -name build -o -name source \) -delete
for mod in libcomposite usb_f_acm u_serial panel-mako mako-backlight evdev overlay spm cpuidle-qcom-spm pwm-clk pwm-vibra krait-cc krait-mux-dump lm3560 nexus-camera-prova \
    slimbus slim-qcom-ctrl regmap-slimbus snd-soc-wcd9310 snd-soc-apq8064 snd-soc-apq8064-slim snd-soc-tpa2028d1; do
    find "$STAGE" -type f \( -name "$mod.ko" -o -name "$mod.ko.zst" -o -name "$mod.ko.xz" -o -name "$mod.ko.gz" \) | tee "$ART/$mod-path.txt"
    test -s "$ART/$mod-path.txt"
done
# K63: il modulo di prova della fotocamera e' quello con il mux e l'arresto sul bus bloccato
llvm-strings "$OUT/drivers/misc/nexus-camera-prova.ko" | grep -F 'spenta per il bus bloccato'
# K66: l'audio: la scheda nel DT e il controller con le porte dati
grep -F 'qcom,apq8064-sndcard' "$ROOT/.k1-work/mako-dtb.dts"
llvm-strings "$OUT/drivers/slimbus/slim-qcom-ctrl.ko" | grep -F 'data ports %d-%d at logical address'
# K67: l'attesa dell'aggancio dei PLL delle CPU con la condizione giusta
llvm-strings "$OUT/drivers/clk/qcom/clk-hfpll.o" | grep -F 'no lock, status'
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/arch/arm/boot/dts/qcom/qcom-apq8064-lg-nexus4-mako.dtb" "$ART/mako.dtb"
cp "$OUT/Module.symvers" "$ART/Module.symvers"
tar -C "$STAGE" -czf "$ART/modules.tar.gz" .
ccache --show-stats > "$ART/ccache.txt"
(cd "$ART"; sha256sum zImage mako.dtb modules.tar.gz resolved.config Module.symvers > SHA256SUMS)
echo "$REV BUILD COMPLETE"
