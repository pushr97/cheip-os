#!/usr/bin/env bash
# Project Nexus: Hammerhead (Nexus 5), kernel H1+: Linux 7.3.8 stable built
# like the Mako kernels (Alpine edge, clang/LLVM 23), with the configuration of
# Nura's linux-postmarketos-qcom-msm8974 6.16.12 brought forward by olddefconfig.
set -euo pipefail
cd /workspace
ROOT=$PWD
HERE=$ROOT/hammerhead-7.3.8
SRC=$ROOT/.h-work/linux
OUT=$ROOT/.h-work/out
STAGE=$ROOT/.h-work/stage
ART=$ROOT/h-artifacts
TAG=v7.3.8
COMMIT=5c986616994475d0e5f56f22dfddd2fadcd2c07b
REV=H35
DTB=qcom-msm8974-lge-nexus5-hammerhead
mkdir -p "$ART" "$OUT" "$STAGE" "$ROOT/.ccache-h"
exec > >(tee "$ART/build.log") 2>&1

apk add --no-cache bash build-base clang llvm lld ccache git curl \
    flex bison bc perl python3 elfutils-dev openssl openssl-dev \
    pahole cpio rsync xz zstd zstd-dev kmod coreutils diffutils findutils linux-headers
clang --version
ld.lld --version
apk info -vv > "$ART/toolchain-packages.txt"
clang --version | grep -Eq 'clang version 23\.'
echo 'd2f30a9c7a50ed7a3b9959381bfa1da0dc1c8376c7ad37c6a59560f7a680caab  hammerhead-7.3.8/nura-6.16.12.config' | sha256sum -c -

# Upstream stable tree, pinned by commit hash (the same one as mako-7.3.8).
git clone --depth=1 --branch "$TAG" \
    https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$SRC"
[[ "$(git -C "$SRC" rev-parse HEAD)" == "$COMMIT" ]]
printf '%s %s\n' "$TAG" "$COMMIT" > "$ART/source-commit.txt"

# Hammerhead patch series (git format-patch against v7.3.8).
git -C "$SRC" -c user.name=project-nexus -c user.email=project-nexus@localhost \
    am --quiet "$HERE"/patches/*.patch
git -C "$SRC" log --oneline "$COMMIT"..HEAD | tee "$ART/patches-applied.txt"
[[ "$(wc -l < "$ART/patches-applied.txt")" == "$(ls "$HERE"/patches/*.patch | wc -l)" ]]

export ARCH=arm LLVM=1 KBUILD_BUILD_USER=project-nexus KBUILD_BUILD_HOST=$REV
# Without this, scripts/setlocalversion appends "+" (series on top of the tag).
export LOCALVERSION=
export CCACHE_DIR="$ROOT/.ccache-h"
export CCACHE_COMPILERCHECK=content
ccache --max-size=2G
cp "$HERE/nura-6.16.12.config" "$OUT/.config"
# H1 changes to Nura's configuration:
# - ramoops (pstore) to read the log of a boot that froze, as on the Mako;
# - msm display driver as a module: on 7.3 it stops without an IOMMU, and
#   built in it would take the screen away from lk2nd's framebuffer;
# - the Qualcomm IOMMU driver, for the display and GPU IOMMUs to come;
# - modules decompressed by the kernel, so busybox insmod loads .ko.zst.
# H2: the Qualcomm watchdog (the RAM tests run unattended: a freeze must
# restart the phone), soft lockup and hung task detectors (panic on them is
# chosen on the command line), and syscon reboot modes built in, so that
# "reboot bootloader" reaches fastboot.
# H3: the generic ARM SMMU driver as a module, for the GPU IOMMU (loaded by
# hand first, so a wrong description cannot stop the boot).
# H14: sound: SLIMbus, the audio services of the ADSP, the WCD9320 codec and
# the PM8941 clock divider (its master clock), all as modules.
# H16: the cameras: the I2C bus and the receiver of the Snapdragon, the two
# sensors and the motor of the lens, all as modules. Only camera drivers.
# H17: the CPU frequency, configured as on the Mako: the Krait clock controller
# as a module (without it nothing changes; init loads it late and a freeze
# there cannot stop the boot), schedutil, the CPUs as cooling devices, and one
# scheduling domain for the four cores, which share the L2.
# H18: the watchdog of the PMIC, which really resets the phone (the one of the
# CPUs expires and nothing happens), and the 450 MHz of the GPU. Compiled for
# speed instead of size and without the preemption checks, as on the Mako.
# H19: NFC (the driver of the Mako) and the netfilter modules that Android in
# a container needs, from nexus-extra.txt.
# H20: the CPU PLLs lock when their first change crosses the VCOs (0055); no
# PMIC watchdog, which on the PM8941 never fires. The one of the CPU does.
# H21: the CPU supply goes back to the voltage of the bootloader before a
# restart (0056).
# H22: NFC switches on (0057), the motion sensor is found at the first try (0058).
# H23: the display can really go off and come back (0060, 0061) with the panel
# asleep (0062), and the battery current is measured (0059).
# H24: suspend: the SoC really sleeps (0067), and the display, the Wi-Fi, the
# sensors and the RPM go through it (0063-0066, 0068).
# H25: the touchscreen and the sensors keep their supplies in suspend (0069).
# H26: the +-5 V of the panel go off with it (0070), and the display, the GPU
# and the CPUs ask for the memory bandwidth they need, when they need it
# (0071-0074). H27: the link the CPUs need for that (0073).
# H28: a request to the RPM only when something changes (0075).
# H29: two programs on the GPU at once, as Android in Waydroid: shared buffers
# stay mapped until their last user (0076), and the GPU starts from a reset
# every time it wakes up (0077).
# H30: after a deep sleep TrustZone gives the OCMEM back to the GPU (0078).
# H31: the memory port of a hung GPU stops before the reset (0079).
# H32: the audio DSP sleeps again after a sound (0080).
# H33: a press of the power key while falling asleep is not lost (0081).
# H34: the Wi-Fi firmware no longer traps at every reassociation (0082), and is
# started again if it ever does (0083). Expedited RCU stalls reported after 21 s
# as everywhere, not 20 ms as on Android.
# H35: the camera's flash (0084), the detection of wired headphones and the
# buttons on their cable (0085), and a sound stream of their own (0086).
"$SRC/scripts/config" --file "$OUT/.config" \
    --set-str LOCALVERSION "-hammerhead-$REV" --disable LOCALVERSION_AUTO \
    --enable PSTORE --enable PSTORE_RAM --enable PSTORE_CONSOLE --enable PSTORE_PMSG \
    --module DRM_MSM --enable QCOM_IOMMU --enable MODULE_DECOMPRESS \
    --enable WATCHDOG --enable WATCHDOG_CORE --enable QCOM_WDT --enable WATCHDOG_SYSFS \
    --enable SOFTLOCKUP_DETECTOR --enable DETECT_HUNG_TASK --enable SYSCON_REBOOT_MODE \
    --module ARM_SMMU \
    --module SLIMBUS --module SLIM_QCOM_NGD_CTRL --module QCOM_APR --module QCOM_SYSMON \
    --module SND_SOC_QCOM --module SND_SOC_MSM8996 --module SND_SOC_WCD9320 --module SPMI_PMIC_CLKDIV \
    --module I2C_QCOM_CCI --module MEDIA_SUPPORT --enable MEDIA_SUPPORT_FILTER \
    --enable MEDIA_CAMERA_SUPPORT --enable MEDIA_PLATFORM_SUPPORT --enable MEDIA_PLATFORM_DRIVERS \
    --enable MEDIA_SUBDRV_AUTOSELECT --enable V4L_PLATFORM_DRIVERS --module VIDEO_QCOM_CAMSS \
    --enable VIDEO_CAMERA_SENSOR --enable VIDEO_CAMERA_LENS \
    --module VIDEO_IMX179 --module VIDEO_MT9M114 --module VIDEO_DW9714 \
    --enable QCOM_HFPLL --enable KRAIT_CLOCKS --module KRAITCC \
    --enable ARM_QCOM_CPUFREQ_NVMEM --enable CPUFREQ_DT --enable CPU_THERMAL --enable CPU_FREQ_THERMAL \
    --disable CPU_FREQ_DEFAULT_GOV_CONSERVATIVE --enable CPU_FREQ_DEFAULT_GOV_SCHEDUTIL --enable SCHED_MC \
    --enable DRM_PANEL_LG_ACX467AKM --enable QCOM_MSM8974_SLEEP \
    --module LEDS_CLASS_FLASH --module V4L2_FLASH_LED_CLASS --module LEDS_PM8941_FLASH \
    --module REGULATOR_QCOM_PM8941_CHG_BOOST --module INPUT_MAX1462X --module QCOM_SPMI_VADC \
    --disable CC_OPTIMIZE_FOR_SIZE --enable CC_OPTIMIZE_FOR_PERFORMANCE --disable DEBUG_PREEMPT
grep -v '^#' "$HERE/nexus-extra.txt" | xargs "$SRC/scripts/config" --file "$OUT/.config"
make -C "$SRC" O="$OUT" CC="ccache clang" olddefconfig
cp "$OUT/.config" "$ART/resolved.config"
python3 "$SRC/scripts/diffconfig" "$HERE/nura-6.16.12.config" "$OUT/.config" | tee "$ART/config-diff.txt"
python3 - "$HERE/nura-6.16.12.config" "$OUT/.config" <<'PY'
import sys
from pathlib import Path
def read(p):
    return dict(line.split("=",1) for line in Path(p).read_text().splitlines() if line.startswith("CONFIG_") and "=" in line)
a,b=read(sys.argv[1]),read(sys.argv[2])
bad=[]
# Must stay as Nura has them: boot, storage, USB gadget, clocks, PMIC, input, power.
same=("ARCH_QCOM SMP VFP NEON HIGHMEM BLK_DEV_INITRD MODULES DEVTMPFS EXT4_FS MMC MMC_SDHCI_MSM "
      "PINCTRL_MSM8X74 QCOM_SCM QCOM_SMD_RPM REGULATOR_QCOM_SMD_RPM REGULATOR_QCOM_SPMI QCOM_CLK_SMD_RPM "
      "MSM_GCC_8974 MSM_MMCC_8974 INTERCONNECT_QCOM_MSM8974 SPMI_MSM_PMIC_ARB MFD_SPMI_PMIC "
      "USB_GADGET USB_CHIPIDEA USB_CHIPIDEA_MSM USB_CHIPIDEA_UDC PHY_QCOM_USB_HS EXTCON_QCOM_SPMI_MISC "
      "USB_CONFIGFS USB_CONFIGFS_NCM USB_CONFIGFS_ACM USB_LIBCOMPOSITE USB_F_NCM USB_F_ACM "
      "KEYBOARD_GPIO INPUT_PM8941_PWRKEY RMI4_I2C CHARGER_BQ24190 BATTERY_MAX17040 BACKLIGHT_LM3630A "
      "DRM_PANEL_SIMPLE DRM_SIMPLEDRM BRCMFMAC MAGIC_SYSRQ QCOM_RMTFS_MEM RTC_DRV_PM8XXX").split()
for k in same:
    key="CONFIG_"+k
    x,y=a.get(key,"n"),b.get(key,"n")
    print(f"{key}: {x} -> {y}")
    if x!=y or y=="n": bad.append(key)
want={"PSTORE":"y","PSTORE_RAM":"y","PSTORE_CONSOLE":"y","PSTORE_PMSG":"y","DRM_MSM":"m",
      "DRM_MSM_MDP5":"y","DRM_MSM_DSI":"y","QCOM_IOMMU":"y","MODULE_DECOMPRESS":"y",
      "WATCHDOG":"y","QCOM_WDT":"y","WATCHDOG_SYSFS":"y","SOFTLOCKUP_DETECTOR":"y",
      "DETECT_HUNG_TASK":"y","SYSCON_REBOOT_MODE":"y","ARM_DMA_USE_IOMMU":"y",
      "ARM_SMMU":"m","SLIMBUS":"m","SLIM_QCOM_NGD_CTRL":"m","QCOM_APR":"m","QCOM_SYSMON":"m",
      "SND_SOC_QDSP6":"m","SND_SOC_MSM8996":"m","SND_SOC_WCD9320":"m","SPMI_PMIC_CLKDIV":"m",
      "I2C_QCOM_CCI":"m","VIDEO_QCOM_CAMSS":"m","VIDEO_IMX179":"m","VIDEO_MT9M114":"m","VIDEO_DW9714":"m",
      "VIDEOBUF2_DMA_CONTIG":"m",
      "DRM_PANEL_LG_ACX467AKM":"y","QCOM_SPMI_IADC":"m",
      "QCOM_HFPLL":"y","KRAITCC":"m","ARM_QCOM_CPUFREQ_NVMEM":"y","CPUFREQ_DT":"y","CPU_THERMAL":"y",
      "CPU_FREQ_DEFAULT_GOV_SCHEDUTIL":"y","SCHED_MC":"y","CC_OPTIMIZE_FOR_PERFORMANCE":"y","NFC_BCM2079X":"m","NETFILTER_XT_MATCH_CONNMARK":"m","IP_NF_NAT":"m","JUMP_LABEL":"y","DEBUG_PREEMPT":"n","QCOM_TSENS":"y","NVMEM_QCOM_QFPROM":"y",
      "LEDS_CLASS_FLASH":"m","V4L2_FLASH_LED_CLASS":"m","LEDS_PM8941_FLASH":"m",
      "REGULATOR_QCOM_PM8941_CHG_BOOST":"m","INPUT_MAX1462X":"m","QCOM_SPMI_VADC":"m",
      "RPMSG_WWAN_CTRL":"m","QCOM_BAM_DMUX":"m","QCOM_Q6V5_MSS":"m","VFAT_FS":"m"}
for k,v in want.items():
    got=b.get("CONFIG_"+k,"n"); print(f"CONFIG_{k}: {got} (want {v})")
    if got!=v: bad.append("CONFIG_"+k)
if bad: raise SystemExit("Critical configuration changed: "+", ".join(bad))
PY
release=$(make -s -C "$SRC" O="$OUT" CC="ccache clang" kernelrelease)
[[ "$release" == 7.3.8*$REV ]]
printf '%s\n' "$release" > "$ART/kernelrelease.txt"
df -h "$ROOT"
make -C "$SRC" O="$OUT" CC="ccache clang" -j"$(nproc)" zImage modules "qcom/$DTB.dtb"
test -s "$OUT/arch/arm/boot/zImage"
test -s "$OUT/Module.symvers"
test -s "$OUT/arch/arm/boot/dts/qcom/$DTB.dtb"
"$OUT/scripts/dtc/dtc" -I dtb -O dts -q "$OUT/arch/arm/boot/dts/qcom/$DTB.dtb" > "$ART/hammerhead.dts"
grep -F 'ramoops@3e8e0000' "$ART/hammerhead.dts"
grep -F 'iommu@fd928000' "$ART/hammerhead.dts"
grep -F 'qcom,msm-iommu-v1-ns' "$ART/hammerhead.dts"
grep -F 'mode-recovery' "$ART/hammerhead.dts"
grep -F 'arm,smmu-v1' "$ART/hammerhead.dts"
# H4: the GPU SMMU also has the GPU core clock, started at 27 MHz
grep -F 'clock-names = "iface", "bus", "core";' "$ART/hammerhead.dts"
grep -F 'assigned-clock-rates = <0x19bfcc0>;' "$ART/hammerhead.dts"
# H5: the GPU SMMU has its own compatible (context banks at 0x8000)
grep -F 'compatible = "qcom,msm8974-smmu-v1", "arm,smmu-v1";' "$ART/hammerhead.dts"
# H7: the secure MDP IOMMU contexts are described again
grep -F 'qcom,msm-iommu-v1-sec' "$ART/hammerhead.dts"
# H13: the battery for the charger, and the fuel gauge scale
# (dtc shows 4352000 = 0x00426800 as the strings "", "Bh": check the property is there)
grep -F 'constant-charge-voltage-max-microvolt = ' "$ART/hammerhead.dts"
grep -F 'monitored-battery' "$ART/hammerhead.dts"
grep -F 'nexus,soc-full-permille = <0x3ca>;' "$ART/hammerhead.dts"
# H14: sound
grep -F 'slim-ngd@fe12f000' "$ART/hammerhead.dts"
grep -F 'apr_audio_svc' "$ART/hammerhead.dts"
grep -F 'qcom,msm8974-sndcard' "$ART/hammerhead.dts"
# H15: the PM8941 GPIO 15 drives the codec clock (it was left as an input)
grep -A8 -F 'codec-mclk-state' "$ART/hammerhead.dts" | grep -F 'output-low'
# H16: the cameras
grep -F 'qcom,msm8974-camss' "$ART/hammerhead.dts"
grep -F 'sony,imx179' "$ART/hammerhead.dts"
grep -F 'onnn,mt9m114' "$ART/hammerhead.dts"
grep -F 'dongwoon,dw9714' "$ART/hammerhead.dts"
# H35: flash and headset detection
grep -F 'qcom,pm8941-flash-led' "$ART/hammerhead.dts"
grep -F 'qcom,pm8941-chg-boost' "$ART/hammerhead.dts"
grep -F 'maxim,max1462x' "$ART/hammerhead.dts"
llvm-strings "$OUT/vmlinux" > "$ROOT/.h-work/vmlinux-strings.txt"
grep -F 'qcom-iommu-fault' "$ROOT/.h-work/vmlinux-strings.txt"
make -C "$SRC" O="$OUT" CC="ccache clang" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
find "$STAGE/lib/modules" -maxdepth 2 -type l \( -name build -o -name source \) -delete
# Modules the first init needs: USB network, keys, touch, and the display tries.
for mod in libcomposite usb_f_ncm u_ether usb_f_acm u_serial pm8941-pwrkey rmi_core rmi_i2c evdev msm simpledrm brcmfmac arm_smmu \
    slim-qcom-ngd-ctrl apr snd-soc-wcd9320 snd-soc-apq8096 q6asm q6adm q6afe clk-spmi-pmic-div \
    i2c-qcom-cci qcom-camss imx179 mt9m114 dw9714 \
    led-class-flash v4l2-flash-led-class leds-pm8941-flash qcom-pm8941-chg-boost max1462x qcom-spmi-vadc \
    qcom_q6v5_mss qcom_bam_dmux rpmsg_wwan_ctrl vfat; do
    find "$STAGE" -type f \( -name "$mod.ko" -o -name "$mod.ko.zst" \) | tee "$ART/$mod-path.txt"
    test -s "$ART/$mod-path.txt"
done
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/arch/arm/boot/dts/qcom/$DTB.dtb" "$ART/hammerhead.dtb"
cat "$ART/zImage" "$ART/hammerhead.dtb" > "$ART/zImage-dtb"
cp "$OUT/Module.symvers" "$ART/Module.symvers"
tar -C "$STAGE" -czf "$ART/modules.tar.gz" .
ccache --show-stats > "$ART/ccache.txt"
(cd "$ART"; sha256sum zImage hammerhead.dtb zImage-dtb modules.tar.gz resolved.config Module.symvers > SHA256SUMS)
echo "$REV BUILD COMPLETE"
