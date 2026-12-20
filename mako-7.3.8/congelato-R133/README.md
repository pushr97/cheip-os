# Nexus 4 (mako): Cheip OS congelato su R133 — 20/12/2026

Il lavoro sul Nexus 4 è fermo. Il telefono di sviluppo ha **R133** nella partizione boot (installata il 19/12 alle 22:42, partizione riletta uguale all'immagine, più avvii verificati). Questa cartella e la release [`mako-r133-congelato`](https://github.com/pushr97/cheip-os/releases/tag/mako-r133-congelato) servono a reinstallarla in futuro.

## Cosa funziona e cosa no

| Area | Stato |
|---|---|
| Kernel | Linux 7.3.8 + 83 patch (`../patches`, numerate fino a 0086), build K50 su GitHub Actions (`mako-7.3.8.yml`) |
| Display, touch, GPU | funzionano; GPU a 200 MHz. Circa 14 % di fotogrammi lenti, soprattutto all'apertura delle app. Con due programmi sulla GPU (es. Cheip Web) a volte si blocca dopo una sospensione: causa non trovata |
| Wi-Fi | funziona, associato a circa 21 s dall'avvio (`scan_offload=0`, patch 0086) |
| Bluetooth | si accende e riceve; `bluealsad` (A2DP sorgente) parte all'avvio. Abbinamento e audio verso cuffie **mai provati** |
| USB | rete NCM + SSH (solo con chiave), riparte dopo il distacco del cavo |
| Batteria | tensione, corrente, temperatura; ricarica 1100 mA da muro, 500 mA dal PC |
| Consumi | circa 0,6 W a riposo a schermo spento (WFI e power collapse) |
| CPUFreq | 384–1512 MHz, schedutil, tensioni di Android (PVS) |
| Sospensione | s2idle funziona, il Wi-Fi si ricollega |
| LED, vibrazione, watchdog | funzionano |
| Audio interno, microfono | **no**: servono il driver del codec WCD9310 e il DSP QDSP6 v4, assenti in mainline |
| Modem, telefonia | **no** |
| Fotocamere | **no** |
| Sensori | **no**: stanno dietro il processore DSPS (firmware e protocollo proprietari) |

Problemi noti: il 19/12, 4 avvii dalla RAM su circa 60 sono finiti sull'immagine installata dopo circa 55 s, probabilmente blocchi a inizio avvio già visti dai kernel K42 in poi. Il 20/12 il telefono si è riavviato da solo durante una lettura continua di 2 GB via SSH (tar del rootfs verso il PC), dopo circa 55 s; causa non trovata, filesystem ripristinato pulito dal journal.

## Cosa c'è qui

- `init-R133`: l'init del ramdisk (log, Wi-Fi con secondo tentativo del WCNSS, Bluetooth e `bluealsad`, shell, SSH).
- `doas`: lo stub che l'init installa nel rootfs.
- `assemble-R133.py`: costruisce l'immagine di boot. Si lancia come `CPUFREQ=1 python3 assemble-R133.py` dalla cartella `revisions/R133` dell'archivio locale.
- `dts/`: il DTB effettivamente usato da R133 non è quello della CI, ma il DT del mako più `mako-cpufreq.dtsi` (OPP dei Krait, GPU a 200 MHz), compilato con `build-dtb.sh` in un albero 7.3.8 con le patch di `../patches` applicate.

Nella release (asset, con SHA256):
- i file della build CI **K50**: `zImage`, `mako.dtb`, `modules.tar.gz`, `Module.symvers`, `resolved.config`, `patches-applied.txt`, `kernelrelease.txt`, `source-commit.txt`, `build.log`, `SHA256SUMS`. Gli artefatti di Actions scadono il 19/03/2027; questi restano.
- `mako-R133.dtb`: il DTB estratto dall'immagine R133 installata (SHA256 `058bb0e5dd73b92ce2a25f16b80e4c04765867a75b25b6c7e115da1fa551e18d`).

## Cosa non è pubblico, e perché

Resta solo nell'archivio locale del progetto (`~/ProjectNexus/mako`). **Va tenuto anche su un disco esterno**: senza questi file R133 non si rimonta identica.

| File locale | Perché non è qui | SHA256 |
|---|---|---|
| `revisions/R133/mako-R133-cheip-cpufreq.img` | contiene la chiave privata host SSH | `479f050ef5d2a1d2bbd72246e5cc47e45e1649478603c11fb86b4886f79120bc` |
| `revisions/R120/mako-R120-cheip-cpufreq.img` (immagine precedente) | come sopra | `ee2baac70950378eeb2690d1cc222ef5843f68bf5402bcce5e8d04459830cc5e` |
| `revisions/R86/mako-R86-rescue.img` (soccorso, anche in recovery) | come sopra | `e58b4c1f24d4cf762eacb782ae2996da9892f2d7c6a946ed8775f7dbd566d903` |
| `secrets/` | chiavi SSH | — |
| `baselines/R48/reference/mako-R31-display-test.img` | header e ramdisk di base usati dall'assemblaggio | `f03aff76a649d3b143eb766977f3b2d9a635a049edc0ec243a79bba4305e44c6` |
| `baselines/R48/kernel/zImage` (R30) | solo per il controllo dell'immagine di base | `e76846046522d5e7bbb1d2436013cd669779c30b47a520f313c0dfa8f76b2895` |
| `rootfs/R77/cheip-R77.ext4` | rootfs iniziale (da qui viene `e2fsck` del ramdisk); contiene firmware proprietari | `4179d7ed0ee82601d57fbec450091ac4f0abcf5d5ef9f029ea4504db2259b961` |
| `backups/rootfs-R133-20261220/` | copia del rootfs del telefono al 20/12: firmware WCNSS, configurazione Wi-Fi, chiavi | vedi il `SHA256SUMS` della cartella |
| `backups/device-20261214/`, `backups/lineage-20261214/` | partizioni originali e LineageOS | — |

## Reinstallare

**A. Il telefono ha ancora il suo rootfs** (caso normale):

```bash
fastboot flash boot mako-R133-cheip-cpufreq.img
```

Prima verificare lo SHA256 qui sopra; dopo, rileggere la partizione `/dev/mmcblk0p6` e confrontarla.

**B. Rimontare l'immagine R133 da zero:**
1. Scaricare gli asset della release in `kernel/K50` e verificare `SHA256SUMS`.
2. Ricreare l'albero: `v7.3.8` stable (commit in `source-commit.txt`) più `git am ../patches/*.patch`, in `kernel/linux-7.3`.
3. Mettere i file di questa cartella in `revisions/R133` e `cpufreq-bozza/`, poi `CPUFREQ=1 python3 assemble-R133.py`.
4. Con le stesse chiavi di `secrets/` l'immagine esce identica (`479f050e…`). Con chiavi nuove cambia solo il ramdisk: kernel e DTB (`058bb0e5…`) devono coincidere.

**C. Il rootfs è perso** (userdata cancellata):
1. `fastboot boot mako-R86-rescue.img` (soccorso, via SSH su USB).
2. `mkfs.ext4 -L cheip-root /dev/mmcblk0p23` e montarla.
3. Estrarre la copia: `zstd -dc cheip-root-R133.tar.zst | ssh … tar -x -C <mount>`. È stata presa il 20/12 dal soccorso R86 con il tar di busybox, con p23 montata in sola lettura; non contiene attributi estesi.
4. `fastboot flash boot mako-R133-cheip-cpufreq.img`.

Il layout delle partizioni è quello di fabbrica (p6 boot, p7 recovery, p22 cache, p23 userdata): vedi `install/README.md` nell'archivio locale.

**D. Tornare ad Android:** factory image Google 5.1.1 per mako, `flash-all`.

## Se un giorno si riprende

- Provare abbinamento e audio con cuffie Bluetooth (unico modo di avere audio su questo telefono).
- Proposta per la shell, mai applicata: `cache-rendering-hint: host.moving;` su `HomeScreen` in `shell/ui/main.slint`, contro i fotogrammi lenti all'apertura delle app.
- Blocchi della GPU con due programmi dopo una sospensione: peggiorano con la frequenza, la concorrenza e l'uso precedente; la frammentazione della memoria non è esclusa.
- Mandare upstream le patch generiche (wcn36xx, Krait) per non doverle riportare a ogni kernel.
