#!/bin/sh
# Project Nexus: Mako: DTB della variante CPUFreq, compilato in locale (cpp + dtc)
# dal DTS del mako nell'albero del kernel più mako-cpufreq.dtsi.
# Uso: cpufreq-bozza/build-dtb.sh <uscita.dtb>
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
K=$HERE/../kernel/linux-7.3
T=$(mktemp -d)
cp "$K/arch/arm/boot/dts/qcom/qcom-apq8064-lg-nexus4-mako.dts" "$T/mako-cpufreq.dts"
echo "#include \"${DTSI:-mako-cpufreq.dtsi}\"" >> "$T/mako-cpufreq.dts"
cd "$K"
cpp -nostdinc -I include -I arch/arm/boot/dts -I arch/arm/boot/dts/qcom -I "$HERE" \
    -I scripts/dtc/include-prefixes -undef -D__DTS__ -x assembler-with-cpp \
    "$T/mako-cpufreq.dts" -o "$T/mako-cpufreq.pp"
dtc -I dts -O dtb -q -o "$1" "$T/mako-cpufreq.pp"
rm -rf "$T"
echo "DTB: $1"
