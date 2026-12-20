import gzip
import struct
import hashlib
import tarfile
import subprocess as sp
from pathlib import Path

def check(ok, msg):
    if not ok:
        raise SystemExit("STOP: " + msg)

def align(n, a):
    return (n + a - 1) // a * a

def sha(data):
    return hashlib.sha256(data).hexdigest()

# R59 (13/12/2026): prima immagine con il kernel K1 (Linux 7.3.8, build GitHub
# Actions pushr97/cheip-os branch mako-7.3.8). Dalla baseline R48 si usa solo
# l'immagine di riferimento R31 (header, ramdisk con busybox); kernel, DTB e
# moduli (evdev, overlay, panel-mako, mako-backlight) vengono da K1.
HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent / "baselines" / "R48"
base = ROOT / "reference"
K1 = HERE.parent.parent / "kernel" / "K50"

old = (base / "mako-R31-display-test.img").read_bytes()
dtb31 = (HERE / "R31.dtb").read_bytes()
dtb32 = (K1 / "mako.dtb").read_bytes()
import os
# R113: il LED (sorgente a 5 V) è approvato dall'autore e provato: sempre attivo.
# CPUFREQ=1: DTB della variante cpufreq-bozza/ (compilato qui in locale dallo
# stesso albero del kernel K33) e governor userspace nella riga di comando.
LED = True
CPUFREQ = os.environ.get("CPUFREQ") == "1"
# R131: DT CPUFreq normale, GPU a 200 MHz di massimo (come R128): a 266 MHz
# i blocchi con due programmi sulla GPU aumentano (tests/20261219-r130-due).
os.environ.setdefault("DTSI", "mako-cpufreq.dtsi")
if CPUFREQ:
    import subprocess, tempfile
    with tempfile.TemporaryDirectory() as td:
        t = Path(td) / "mako-cpufreq.dtb"
        subprocess.run([str(HERE.parent.parent / "cpufreq-bozza" / "build-dtb.sh"), str(t)], check=True)
        dtb32 = t.read_bytes()
    print("DTB: variante CPUFreq (cpufreq-bozza/" + os.environ["DTSI"] + ")")
if not LED:
    import subprocess, tempfile
    with tempfile.TemporaryDirectory() as td:
        t = Path(td) / "mako.dtb"
        t.write_bytes(dtb32)
        subprocess.run(["fdtput", "-d", str(t), "/soc/ssbi@500000/pmic/charger@204",
                        "qcom,led-source"], check=True)
        dtb32 = t.read_bytes()
    print("DTB: qcom,led-source tolta (niente scrittura della sorgente dei LED)")
else:
    print("DTB: qcom,led-source tenuta (LED=1)")
init = (HERE / "init-R133").read_bytes()
doas = (HERE / "doas").read_bytes()
# R85: chiave pubblica SSH di sviluppo (la privata resta in mako/secrets sul PC)
pubkey = (HERE.parent.parent / "secrets" / "mako_ed25519.pub").read_bytes()
check(pubkey.startswith(b"ssh-ed25519 ") and pubkey.count(b"\n") == 1, "Chiave pubblica inattesa")
# R93: chiave host fissa (la stessa del soccorso R86): il PC la conosce gia'.
# La privata finisce nell'immagine: l'immagine R93 non va mai pubblicata.
hostkey = (HERE.parent.parent / "secrets" / "mako_host_ed25519").read_bytes()
hostpub = (HERE.parent.parent / "secrets" / "mako_host_ed25519.pub").read_bytes()
check(hostkey.startswith(b"-----BEGIN OPENSSH PRIVATE KEY-----"), "Chiave host inattesa")
check(hostpub.startswith(b"ssh-ed25519 "), "Chiave host pubblica inattesa")

# R93: e2fsck (con librerie musl) dal rootfs R77, per controllare la root prima
# di montarla. Estratto con debugfs, senza montare l'immagine.
import os, tempfile
FSCK = Path(tempfile.mkdtemp(prefix="r87-fsck-"))
sp.check_call(["python3", str(HERE.parent.parent / "tools" / "rootfs-extract.py"),
               str(HERE.parent.parent / "rootfs" / "R77" / "cheip-R77.ext4"), str(FSCK),
               "/usr/sbin/e2fsck"], stdout=sp.DEVNULL)
fsck_entries = []  # (nome, dati, modo)
for dp, dns, fns in sorted(os.walk(FSCK)):
    for n in sorted(dns + fns):
        f = Path(dp) / n
        rel = str(f.relative_to(FSCK))
        if rel in ("lib", "usr/sbin"):
            continue  # nel ramdisk lib/ e' una cartella vera; e2fsck sta in usr/bin
        if f.is_symlink():
            fsck_entries.append((rel, os.readlink(f).encode(), 0o120777))
        elif f.is_dir():
            fsck_entries.append((rel, b"", 0o40755))
        else:
            fsck_entries.append((rel, f.read_bytes(), 0o100755 if os.access(f, os.X_OK) else 0o100644))
names = [e[0] for e in fsck_entries]
check("usr/bin/e2fsck" in names and "usr/lib/ld-musl-armhf.so.1" in names, "e2fsck incompleto")
fsck_entries.sort(key=lambda e: (e[0].count("/"), e[0]))

art = ROOT / "kernel"
release = (K1 / "kernelrelease.txt").read_text().strip()
check(release.startswith("7.3.8") and release.endswith("-K50"), "Release K50 inattesa: " + release)

check(sha(dtb31) ==
    "2bc2292ea09931b3b25af4049bb6ab354af9121c5d2046830a7e720ed31b579f",
    "DTB R31 inatteso")

check(old[:8] == b"ANDROID!", "Header Android assente")

ks, ka, rs, ra, ss, sa, ta, page, hv, osv = \
    struct.unpack_from("<10I", old, 8)

check((ka, ra, page, hv, ss) ==
    (0x80208000, 0x84200000, 2048, 0, 0),
    "Layout inatteso")

kernel = old[page:page+ks]
roff = page + align(ks, page)
ramdisk = old[roff:roff+rs]

check(kernel.endswith(dtb31), "DTB R31 non corrispondente")
check(kernel[:-len(dtb31)] == (art / "zImage").read_bytes(),
      "Kernel R30 non corrispondente")

# Il riferimento R31 si verifica ancora contro R30; poi si sostituisce l'intero kernel.
new_kernel = (K1 / "zImage").read_bytes() + dtb32

print("OK: riferimento R31 verificato; kernel K1 + DTB K1")

# Estrazione dei moduli e delle relative dipendenze.
mods = {}
loading = set()
out = Path("modules-R32")
out.mkdir(exist_ok=True)

with tarfile.open(K1 / "modules.tar.gz") as t:
    index = {}

    for m in t.getmembers():
        if m.isfile() and m.name.endswith(".ko.zst"):
            key = Path(m.name).name[:-7].replace("-", "_")
            check(key not in index, "Modulo ambiguo: " + key)
            index[key] = m

    def load(name):
        name = name.replace("-", "_")

        if name in mods:
            return

        check(name not in loading, "Dipendenza circolare")
        check(name in index, "Modulo mancante: " + name)
        loading.add(name)

        data = sp.check_output(
            ["zstd", "-dc"],
            input=t.extractfile(index[name]).read()
        )

        path = out / (name + ".ko")
        path.write_bytes(data)

        vm = sp.check_output(
            ["modinfo", "-F", "vermagic", str(path)],
            text=True
        ).strip()

        check(vm.split()[0] == release,
              "Vermagic incompatibile: " + name)

        deps = sp.check_output(
            ["modinfo", "-F", "depends", str(path)],
            text=True
        ).strip()

        for dep in filter(None, deps.split(",")):
            load(dep)

        mods[name] = data
        loading.remove(name)
        print("OK modulo:", name)

    load("evdev")
    load("overlay")
    load("wcn36xx")  # Wi-Fi WCNSS (R64): porta con sé mac80211, cfg80211 e dipendenze
    load("usb_f_acm")  # R78: gadget USB seriale (porta con sé u_serial e libcomposite)
    load("usb_f_ncm")  # R85: rete USB NCM (porta con sé u_ether)
    # R93: Bluetooth del WCN3660 via SMD (porta con sé bluetooth e btqca),
    # profili RFCOMM, BNEP (rete) e HIDP (tastiere, mouse)
    load("btqcomsmd")
    load("rfcomm")
    load("bnep")
    load("hidp")
    load("cpuidle_qcom_spm")  # R103: power collapse (porta con sé spm), caricato dall'init dopo

    # R93: moduli di prova NON caricati all'avvio (cartella test-modules):
    # SLIMbus (core e gestore APQ8064) e il driver minimo del codec WCD9310.
    # Si caricano a mano via SSH, con il watchdog dell'init gia' attivo.
    test_mods = {}
    for name in ("slimbus", "slim_qcom_ctrl", "snd_soc_wcd9310", "pwm_clk", "pwm_vibra", "krait_mux_dump", "krait_cc"):
        check(name in index, "Modulo di prova mancante: " + name)
        data = sp.check_output(["zstd", "-dc"], input=t.extractfile(index[name]).read())
        tp = out / (name + ".ko")
        tp.write_bytes(data)
        vm = sp.check_output(["modinfo", "-F", "vermagic", str(tp)], text=True).strip()
        check(vm.split()[0] == release, "Vermagic incompatibile: " + name)
        test_mods[name] = data
        print("OK modulo di prova:", name)

    # Pannello e backlight ora sono moduli del kernel K1: sostituiscono i .ko R31
    # nel ramdisk (stesso nome file, caricati da init con insmod).
    root_mods = {}
    for name in ("panel_mako", "mako_backlight"):
        before = set(mods)
        load(name)
        root_mods[name] = mods.pop(name)
        extra = set(mods) - before
        check(not extra, "Dipendenze inattese per " + name + ": " + ", ".join(sorted(extra)))

# Modifica CPIO, preservando tutti i componenti originali.
raw = gzip.decompress(ramdisk)
result = bytearray()
pos = 0
found = set()

def append_entry(name, data, mode, ino):
    nb = name.encode() + b"\0"
    fields = [
        ino, mode, 0, 0, 1, 0, len(data),
        0, 0, 0, 0, len(nb), 0
    ]
    result.extend(b"070701")
    result.extend("".join(
        f"{v:08x}" for v in fields
    ).encode())
    result.extend(nb)
    result.extend(b"\0" * (-len(result) % 4))
    result.extend(data)
    result.extend(b"\0" * (-len(result) % 4))

while True:
    h = bytearray(raw[pos:pos+110])

    check(h[:6] in (b"070701", b"070702"),
          "Formato CPIO inatteso")

    size = int(h[54:62], 16)
    nsize = int(h[94:102], 16)

    name_end = pos + 110 + nsize
    nb = raw[pos+110:name_end]
    name = nb[:-1].decode()
    normal = name.removeprefix("./")

    start = align(name_end, 4)
    end = align(start + size, 4)

    check(end <= len(raw), "CPIO incompleto")

    if name == "TRAILER!!!":
        check(not any(raw[end:]), "Dati CPIO aggiuntivi")
        check("r32-modules" not in found,
              "Directory moduli gia presente")

        # R85: niente gpu-probe/cpu-mhz (diagnostica R50-R84); chiave SSH autorizzata.
        append_entry("cheip-ssh", b"", 0o40755, 0x71000000)
        append_entry("cheip-ssh/authorized_keys", pubkey, 0o100644, 0x71000001)
        append_entry("cheip-ssh/ssh_host_ed25519_key", hostkey, 0o100600, 0x71000002)
        append_entry("cheip-ssh/ssh_host_ed25519_key.pub", hostpub, 0o100644, 0x71000003)
        append_entry("cheip-files", b"", 0o40755, 0x71000010)
        append_entry("cheip-files/doas", doas, 0o100755, 0x71000011)
        # e2fsck: cartelle prima dei file; il loader musl anche in lib/ (PT_INTERP)
        for i, (n, data, mode) in enumerate(fsck_entries):
            check(n not in found, "Gia' nel ramdisk: " + n)
            append_entry(n, data, mode, 0x72000000 + i)
        append_entry("lib/ld-musl-armhf.so.1", b"../usr/lib/ld-musl-armhf.so.1", 0o120777, 0x72000fff)

        FW = HERE.parent.parent / "firmware" / "android-vendor"
        ino = 0x74000000
        for d in ("lib", "lib/firmware", "lib/firmware/wlan", "lib/firmware/wlan/prima"):
            if d not in found:
                append_entry(d, b"", 0o40755, ino); ino += 1
        for f in ("wcnss.mdt", "wcnss.b00", "wcnss.b01", "wcnss.b02", "wcnss.b04", "wcnss.b05",
                  "wlan/prima/WCNSS_qcom_wlan_nv.bin", "wlan/prima/WCNSS_cfg.dat"):
            append_entry("lib/firmware/" + f, (FW / f).read_bytes(), 0o100644, ino); ino += 1
        append_entry("test-modules", b"", 0o40755, 0x73000000)
        for i, (mod, data) in enumerate(test_mods.items()):
            append_entry(f"test-modules/{mod}.ko", data, 0o100644, 0x73000001 + i)
        append_entry("r32-modules", b"", 0o40755, 0x70000000)

        for i, (mod, data) in enumerate(mods.items()):
            append_entry(
                f"r32-modules/{i:02d}-{mod}.ko",
                data, 0o100644, 0x70000001+i
            )

        result.extend(raw[pos:])
        break

    if normal == "bands":
        found.add(normal)
        pos = end
        continue

    # R92: bin/sh come collegamento a busybox (nel ramdisk R31 era una copia)
    if normal == "bin/sh":
        append_entry(name, b"busybox", 0o120777, int(h[6:14], 16))
        found.add(normal)
        pos = end
        continue

    replace = {"init": init,
               "panel-mako.ko": root_mods["panel_mako"],
               "mako-backlight.ko": root_mods["mako_backlight"]}
    if normal in replace:
        data = replace[normal]
        check(int(h[38:46],16) == 1, "Hardlink " + normal)
        h[54:62] = f"{len(data):08x}".encode()

        if h[:6] == b"070702":
            h[102:110] = \
                f"{sum(data) & 0xffffffff:08x}".encode()

        result.extend(h)
        result.extend(nb)
        result.extend(b"\0" * (-len(result) % 4))
        result.extend(data)
        result.extend(b"\0" * (-len(result) % 4))
    else:
        result.extend(raw[pos:end])

    found.add(normal)
    pos = end

check("bands" in found, "bands non trovato")
for name in ("init", "mako-backlight.ko",
             "panel-mako.ko", "bin/busybox"):
    check(name in found, "Componente R31 assente: " + name)

# R92: ramdisk compresso con xz (CRC32, come vuole il kernel). Nato per
# un'ipotesi poi smentita (R91 col ramdisk gzip da 5,4 MB e' partita dalla
# eMMC il 15/12 alle 01:44 e alle 04:44); resta perche' e' piu' piccolo.
new_ramdisk = sp.run(["xz", "--check=crc32", "--lzma2=preset=9e,dict=1MiB", "-c"],
                     input=bytes(result), capture_output=True, check=True).stdout
check(len(new_ramdisk) < 4_500_000, "Ramdisk troppo grande: %d" % len(new_ramdisk))

def boot_id(k, r):
    h = hashlib.sha1()

    for data in (k, r, b""):
        h.update(data)
        h.update(struct.pack("<I", len(data)))

    return h.digest()

check(old[576:596] == boot_id(kernel, ramdisk),
      "Boot ID originale inatteso")

check(not any(old[roff+align(rs,page):]),
      "Dati aggiuntivi nella boot image originale")

header = bytearray(old[:page])
# R93: cmdline del sistema installato (panic=10: un panic riavvia, non blocca;
# loglevel=4: meno testo sulla seriale durante l'avvio)
# R124: R123 con il kernel K46 (K45 + 0082 errori IOMMU sull'interrupt non
# sicuro, + 0083 spegnimento del pannello in .disable); init di R123.
# R133: R131 con l'init che avvia bluealsad (audio Bluetooth A2DP) se installato.
# R131: R130 con il DT della GPU a 200 MHz (mako-cpufreq.dtsi), init di R130
# con le etichette R131 e il commento sul WCNSS corretto.
# R130: R129 con il kernel K50 (K49 + 0086: parametro scan_offload di wcn36xx)
# e l'init che carica wcn36xx con scan_offload=0.
# R129: R128 con il DT della GPU fino a 266,667 MHz (mako-gpu266.dtsi), init
# di R128 con le etichette R129.
# R128: R127 con il kernel K49 (K48 + 0085: wcn36xx ricorda lo scan offload
# che il firmware non gestisce, niente piu' attese di 10 s a ogni avvio).
# R127: R126 (K48) con l'init che riconosce il WCNSS rifiutato da TrustZone,
# lo registra e riprova una volta, e non aspetta hci0 se il WCNSS e' spento.
# R126: R124 con il kernel K48 (K46 + 0084 wcn36xx senza il canale 144) e
# l'init con la prova del power collapse e del CPUFreq legata alla revisione.
# R123: R122 con il kernel K45 (K42 + attesa del flush mdp4, senza le prove
# K43/K44) e l'init senza "taskset -c 0": la shell usa tutti e quattro i core.
# R122: come R120 con il kernel K42 (correzioni dei clock della GPU K39-K41, GPU
# a 200 MHz di massimo); init di R120 con le etichette R122. Senza la patch IOMMU
# di K43, che con la shell accesa fa bloccare di piu' la GPU.
# R121: come R120 con il kernel K43 (msm_iommu invalida lo stesso intervallo in
# tutti i contesti); init di R120 con le etichette R121.
# R120: come R118 (kernel K38, stessa riga), cambia solo l'init: registro degli
# avvii e delle uscite, riavvii voluti che chiudono le prove (18/12/2026).
# R118: come R117, variante CPUFREQ=1 con la GPU a 200 MHz al massimo.
# R117: come R116, CPUFreq automatico nella variante CPUFREQ=1 (schedutil).
# R116: come R115 con kernel K38 (PLL_CLAMP: CPU0 a piena velocità).
# R115: come R114 con kernel K37 (CP15 c15/c0/2 bit 10 dopo il power collapse).
# R114: come R113 con kernel K35 (AVS del Krait attorno al power collapse).
# R113: come R112 con kernel K34, LED sempre attivo, variante CPUFREQ=1.
# R112: come R111 con kernel K32 (krait_mux_dump nei moduli di prova; krait_cc
# tolto: il suo probe potrebbe bloccare il telefono, vedi CPUFREQ-ANALISI).
# R111: come R110 con kernel K31. Senza LED=1 nell'ambiente il DTB perde
# qcom,led-source (niente scrittura della sorgente dei LED nel registro del
# caricatore); con LED=1 la tiene e il nome dell'immagine finisce in "-led".
# R110: come R108, con la variante "ztos" (SESSION=ztos: cheip.session=ztos).
# R108: come R107 (kernel K29, krait_cc nei moduli di prova).
# R107: come R106 (kernel K28, vibrazione nei moduli di prova).
# R106: come R105 (kernel K27).
# R105: come R104 (kernel K26).
# R104: come R103 (kernel K25).
# R103: riga di R98; con HEADLESS=1 nell'ambiente anche cheip.headless
# (immagine di prova senza schermo, nome mako-R103-headless.img).
# R98: stessa riga di R97, kernel K21 (extcon del cavo USB).
# R97: stessa riga di R96 (cambia solo l'init).
# R96: stessa riga di R95, kernel K20 (limite di ingresso USB scrivibile).
# R95: stessa riga di R94, kernel K19 (pre-carica del PM8921 al massimo).
# R94: watchdog avviato dal kernel (K18, patch 0039) e tenuto vivo dal nucleo
# watchdog finche' l'init non apre /dev/watchdog; se l'init non lo apre entro
# 90 s (avvio bloccato prima dell'init), il watchdog riavvia il telefono.
cmdline = (b"console=ttyMSM2,115200n8 loglevel=4 fw_devlink=permissive panic=10 rdinit=/init"
           b" qcom_wdt.start_at_boot=1 watchdog.open_timeout=90"
           + (b" cheip.headless" if os.environ.get("HEADLESS") == "1" else b"")
           + (b" cheip.session=ztos" if os.environ.get("SESSION") == "ztos" else b"")
           )
check(old[64:576].rstrip(b"\0") == b"console=ttyMSM2,115200n8 loglevel=8 fw_devlink=permissive rdinit=/init", "Cmdline R31 inattesa")
header[64:576] = cmdline.ljust(512, b"\0")
struct.pack_into("<I", header, 8, len(new_kernel))
struct.pack_into("<I", header, 16, len(new_ramdisk))
header[576:596] = boot_id(new_kernel, new_ramdisk)

def pad(data):
    return data + b"\0" * (-len(data) % page)

image = bytes(header) + pad(new_kernel) + pad(new_ramdisk)

dest = Path(("mako-R133-headless" if os.environ.get("HEADLESS") == "1" else
             "mako-R133-ztos" if os.environ.get("SESSION") == "ztos" else "mako-R133-cheip")
            + ("-cpufreq" if CPUFREQ else "") + ".img")
dest.write_bytes(image)

print("\n===== R133 ASSEMBLATA =====")
print("Kernel:", release)
print("Moduli aggiunti:", ", ".join(mods))
print("Moduli sostituiti:", ", ".join(root_mods))
print("Immagine:", dest)
print("Dimensione:", len(image))
print("SHA256:", sha(image))
