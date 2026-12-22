# ProjectMako K1 — Linux 7.3.8 per LG Nexus 4 (mako)

Prima build del kernel su Linux 7.3.8 stabile (sostituisce R30, apq8064-mainline 7.2 @ 9e45147).

- Sorgente: `git.kernel.org` stable, tag `v7.3.8`, commit `5c986616994475d0e5f56f22dfddd2fadcd2c07b` (verificato dallo script).
- Patch: `patches/` (20, `git format-patch v7.3.8..mako-7.3.8`), applicate con `git am`:
  - 0001–0016: dal fork apq8064-mainline (v7.2..9e45147), solo quelle utili ad APQ8064/mako (IOMMU, MDP4, driver_managed_dma, RMI4, clock USB, extcon PM8921, pinctrl ssbi no-inversion, chipidea udc). Escluse: Galaxy S4, MSM8960, expressatt/huashan, e il drain VBIF già presente in 7.3 (be0e82b8e0c9).
  - 0017: `drm/msm/a3xx: skip VBIF XIN halt where the ports do not latch it` — sull'A320 il XIN halt non esiste (CTRL0 rilegge 0): senza questa patch ogni runtime suspend gira a vuoto 1 s e blocca le submit (lag dell'interfaccia).
  - 0018: device tree del mako (display, backlight, touch, GPU 200 MHz, USB periferica). Il controller dei clock Krait è escluso finché non si capisce il blocco della R58 (ramo locale `kraitcc-7.3.8`).
  - 0019: pannello LGIT e backlight LM3530 nel tree, come moduli `panel-mako.ko` e `mako-backlight.ko`.
  - 0020: sequenza clock/reset USB della R30 (`mako-r30/patch-usb.py`).
- Config: `R23-original.config` (postmarketOS, come R30) + `olddefconfig` + `DRM_PANEL_LGIT_MAKO=m`, `BACKLIGHT_MAKO_LM3530=m`, `HW_RANDOM_QCOM=m`. `QCOM_SPM` resta spento (porterebbe i core a 1,3 V: va con CPUFreq).
- Artefatti (`mako-K1`): `zImage`, `mako.dtb`, `modules.tar.gz`, `Module.symvers`, `resolved.config`, `config-diff.txt`, `patches-applied.txt`, `build.log`, `SHA256SUMS`.

Sorgente git delle patch: `~/ProjectNexus/mako/kernel/linux-7.3`, branch `mako-7.3.8` (sul PC del progetto).

## K2

K1 + `0021 drm/msm/a3xx: soft reset the core before hw_init`. Con la sola 0017 il runtime suspend della GPU riesce, ma la ripresa blocca la GPU circa una volta su quattro (R60: 31 hangcheck in 5 minuti, CP fermo a rptr 32, RBBM_STATUS 0x80004001); il recovery, che fa un soft reset prima di hw_init, la sblocca sempre. K2 fa lo stesso soft reset all'inizio di ogni hw_init. Artefatto `mako-K2`, release `7.3.8-postmarketos-qcom-apq8064-K2`.

## K3

K2 risolve gli hang dopo il resume ma ogni resume costa 201 ms (contro 1,4 ms): il soft reset rende la GPU occupata per 200 ms. Causa vera: `a3xx_hw_init()` carica il microcode PM4/PFP senza fermare prima il micro engine (a2xx lo ferma "to avoid ucode upload issues"); dopo un runtime suspend che spegne solo i clock il CP è ancora in esecuzione. K3 = K1 + `0021 drm/msm/a3xx: halt the micro engine before loading the ucode` (al posto del soft reset). Artefatto `mako-K3`.

## K4 (base scelta: K2)

K3 (halt del micro engine) non evita gli hang dopo il resume (R62: 32 hangcheck), quindi la base resta K2 (soft reset prima di hw_init). Con autosuspend GPU a 1 s (impostato da init via sysfs) R63 è "molto fluida". K4 = patch di K2 + config `QCOM_PM8XXX_XOADC=y` e `SENSORS_IIO_HWMON=y`: ADC della PM8921 (tensione batteria, VPH, DC in, temperature) esposto in `/sys/class/hwmon` tramite il nodo `iio-hwmon` già presente in `pm8921.dtsi`. Artefatto `mako-K4`.

## K5

K4 + `0022 drm/msm: handle a busy counter that restarted in devfreq`: il soft reset di K2 azzera il contatore di attività della GPU, la differenza in `msm_devfreq_get_dev_status()` andava in negativo e il `WARN_ON` stampava una traccia completa a ogni resume (R64). Artefatto `mako-K5`.

## K6

K5 + `0023 wifi: wcn36xx: fall back to software scan when scan offload gets no answer`: il firmware WCN3660 (API 1.4.1.2) dichiara SCAN_OFFLOAD ma non risponde a UPDATE_CHANNEL_LIST/START_SCAN_OFFLOAD (R65: timeout 2 × 10 s, 0 reti). Artefatto `mako-K6`.

## K7

K6 + `0024 wifi: wcn36xx: take the scan channel from mac80211 during a software scan`: durante la scansione software il driver prendeva banda e canale dal descrittore (`rf_band`), che il firmware WCN3660 lascia a 0; ogni trama a 2,4 GHz finiva su un canale a 5 GHz (1 → 36, 6 → 56…). R67: firmware sintonizzato su tutti i canali 1–14, 0 reti a 2,4 GHz e 21 "a 5 GHz".

E `0025 iio: adc: qcom-pm8xxx-xoadc: use the vendor ANA/DIG parameters on PM8921`: il driver scriveva ANA_PARAM/DIG_PARAM con la sequenza della PM8058 (bit di abilitazione del filtro digitale mai acceso); il driver Android della PM8921 scrive 0xa0 in entrambi. R68: dalla seconda conversione ogni canale restituisce lo stesso codice (~49720). Artefatto `mako-K7`.

## K8

K7 più `0026 iio: adc: qcom-pm8xxx-xoadc: set the input reference of every channel`: `pm8xxx_xoadc_parse_channel()` non assegnava mai `amux_ip_rsv`, quindi ogni conversione usava `AMUX_RSV0` (XO_IN/XOADC_GND) invece di `AMUX_RSV1` (PMIC_IN/XOADC_GND): tutti i canali restituivano il codice di 0 V (R72/R74, confronto dei registri con Android). La patch toglie anche il commento di `0025` che dava la colpa al filtro digitale. Artefatto `mako-K8`.

## K9

K8 più `0027 usb: chipidea: msm: vote the TCXO D0 buffer before the USB clocks`: il controller USB partiva solo in alcuni avvii (`usb_hs1_xcvr_clk status stuck at 'off'`, 7 fallimenti su 9 log R61–R77). Il driver vendor `msm_otg` vota il buffer TCXO D0 prima di qualsiasi clock USB; mainline non vota mai i buffer XO dell'RPM. Clock opzionale `xo` (`RPM_XO_D0`) acceso per primo, `RPM_XO_D0` come riferimento del PHY nel DT del mako, tentativi ripetuti sul clock del transceiver con il numero di tentativi nel log. Artefatto `mako-K9`.

## K10

K9 più `0028 usb: chipidea: msm: recover a transceiver clock stuck at off`: in R78 il voto TCXO D0 non è bastato (10 tentativi in 2 s, sempre "stuck at off"). Il codice dei clock vendor in quel caso avvisa soltanto e prosegue con reset di PHY e link. Ora: registri USBCMD/USBSTS/PORTSC/HS_PHY_CTRL nel log prima e dopo, e tentativi in sequenza (diretto, dopo aver tolto PORTSC.PHCD, dopo il reset POR del PHY, dopo il reset del link) con il passo riuscito nel log. Artefatto `mako-K10`.

## K11

K10 più `0029 clk: qcom: rcg: release an M/N counter left in reset on enable` (il framework salta set_rate se la frequenza lasciata dal bootloader coincide, quindi un contatore M/N lasciato in reset non viene mai rilasciato; Android riprogramma sempre) e `0030` (solo diagnostica ProjectMako: registri GCC dell'USB e PLL8 nel log, sola lettura). R79/R80: né il reset di PHY/link né L3 sempre accesa fanno partire il transceiver. Artefatto `mako-K11`.

## K12

K11 senza `0029` (R81: il contatore non era in reset) e con `0031 clk: qcom: rcg: only apply M/N when the counter is enabled`. Causa trovata in R81 dai registri GCC: il bootloader lascia `usb_hs1_xcvr_src` con NS `0x00e40043` (PLL8, M/N 5/32, modalità dual edge, **bit 8 di abilitazione del contatore a 0**). `clk_rcg_recalc_rate()` ignorava quel bit e dichiarava 60 MHz, quindi il framework saltava `set_rate` (l'unica che lo accende) e il clock non partiva mai: "stuck at off". Android riprogramma sempre il clock. Artefatto `mako-K12`.

## K13

K12 più `0032 power: supply: add a minimal Qualcomm PM8921 charger driver` e `0033` (DT: nodo del caricatore in pm8921.dtsi, batteria LG 2100 mAh del mako con 4,36 V, 900 mA, fine carica 100 mA, 0–45 °C e tabelle OCV a 0/25/40 °C). In Linux il caricatore restava con i limiti del bootloader (3,6 V, 325 mA, ingresso USB 1,5 A, abilitazione automatica spenta): la batteria non caricava. Il driver programma i limiti (sicurezza = valore di carica), ingresso USB 500 mA, timer 512 min, abilita la ricarica, la sospende fuori 0–45 °C, espone `pm8921-usb` e `pm8921-battery` (con percentuale dalla tabella OCV). `CONFIG_CHARGER_QCOM_PM8921=y`. Artefatto `mako-K13`.

## K14

K13 più `0034`: il caricatore sospende la ricarica se la temperatura della batteria non è leggibile (R83: dopo il ricollegamento dell'XOADC i canali IIO del caricatore restavano sul dispositivo vecchio e il controllo della temperatura smetteva in silenzio). Artefatto `mako-K14`.

## K15

K14 più `0035`: il caricatore azzera un errore di carica rimasto memorizzato nella PMIC (all'avvio, a ogni collegamento USB e al massimo 3 volte per collegamento), registra lo stato della macchina a stati di carica, ferma il timer di enumerazione USB e disattiva il watchdog del caricatore come il driver Android. Dopo l'installazione (R88) il telefono restava "Not charging" con il cavo collegato anche dopo averlo ricollegato. Artefatto `mako-K15`.

## K16

K15 con la configurazione per il Bluetooth del WCN3660 (`BT_QCOMSMD`, RFCOMM, BNEP come moduli, `CRYPTO_CMAC` integrato per l'abbinamento LE) e il sensore frontale `VIDEO_MT9M114` come modulo (prove sulla fotocamera). Il controller SLIMbus dell'APQ8064 (`SLIM_QCOM_CTRL`, `qcom-ctrl.c`) non esiste più in Linux 7.3: rimosso da mainline. Nessuna patch nuova. Artefatto `mako-K16`.

## K17

K16 più tre patch per la prima prova sull'audio del Nexus 4: `0036` ripristina il driver del gestore SLIMbus dell'APQ8064/MSM8960 (`qcom-ctrl.c`, rimosso da mainline, identico alla v6.6 salvo il `remove` void), `0037` descrive il controller SLIMbus (LPASS 0x28080000, SPI 33, clock LCC, pin 40/41) e il codec WCD9310 (e_addr 0x217/0x60, dispositivi 0,0 e 1,0, reset su PM8921 GPIO 34 alimentato da S4), `0038` aggiunge un driver minimo che toglie il reset al codec e ne legge l'identificativo. Tutto come moduli (`SLIMBUS`, `SLIM_QCOM_CTRL`, `SND_SOC_WCD9310`), da caricare a mano per le prove. Il sensore MT9M114 è tolto: il mako monta IMX111 e IMX119. Artefatto `mako-K17`.

## K18

K17 più `0039`: il watchdog KPSS può partire già all'avvio del kernel (parametro `qcom_wdt.start_at_boot=1`); il nucleo watchdog lo tiene vivo finché l'init non apre `/dev/watchdog`, e con `watchdog.open_timeout` un avvio che non arriva mai all'init finisce in un riavvio invece che in un telefono fermo sulla schermata di avvio a scaricare la batteria (notte del 15/12: R91 bloccata prima dell'init, batteria dal 19 % a zero). `WATCHDOG_SYSFS` integrato per leggere `bootstatus`. Artefatto `mako-K18`.

## K19

K18 più `0040`: pre-carica del PM8921 al massimo. Sotto la soglia della carica veloce il PMIC carica a corrente ridotta (lineare a ITRKL, poi a commutazione a IWEAK) per al più TTRKL minuti, poi dichiara fallito il ciclo. Il bootloader lascia i valori di accensione (timer di 15 minuti secondo il fornitore): partendo da batteria vuota, il sistema acceso consuma più della corrente di pre-carica, il timer scade e il telefono si scarica anche collegato al caricatore. Il driver ora registra i valori trovati e imposta ITRKL 200 mA (il massimo, circa C/10), IWEAK 525 mA e il timer più lungo; soglie di tensione invariate. Il nome dell'artefatto ora viene da `REV` in `build.sh` (fino a K18 restava `mako-K17`).

Correzione (15/12 sera): al primo avvio K19 ha letto `trickle at probe: 200 mA below 2800 mV, 525 mA below 3200 mV, 15 min (8f fb 0e)`: le correnti di pre-carica erano già al massimo, è cambiato solo il timer (da 15 a 32 minuti). La causa della mancata ricarica è un'altra (vedi K20).

## K20

K19 più `0041`: il limite di corrente in ingresso dalla USB diventa leggibile e scrivibile (`/sys/class/power_supply/pm8921-usb/input_current_limit`). Con K19 in carica veloce a 500 mA, a schermo spento e shell ferma, la batteria restava piatta a 3,54 V e il telefono saliva a 32 °C: a riposo il sistema consuma più o meno quello che entra (circa 2 W), e alla batteria non resta niente. Il PMIC non distingue un caricatore da muro da un computer, quindi il driver parte sempre da 500 mA e torna a 500 mA a ogni collegamento o distacco del cavo; lo spazio utente può alzare il limite fino a 1100 mA (il massimo di Android originale sui caricatori da muro) quando sa che dall'altra parte del cavo non c'è un computer. Valori possibili del PM8921: 100, 500, 700, 850, 900, 1100 mA (il valore scritto si arrotonda per difetto). Ogni cambio finisce nel log del kernel (`USB input limit A -> B mA`), e all'avvio il driver registra anche VIN_MIN lasciato dal bootloader.


## K21

K20 più `0042` e `0043`. Dopo il primo distacco del cavo la porta USB non ripartiva più: il gadget restava "not attached" fino al riavvio, qualunque cosa si collegasse. Il motivo: quando manca VBUS, il controller ChipIdea fa spegnere il PHY alla sua parte MSM, e un PHY spento non può accorgersi del cavo che torna. Con `0042` il driver di carica pubblica lo stato della linea USBIN_VALID come extcon (EXTCON_USB), come fa il caricatore smbb delle schede msm8974. Con `0043` il device tree del mako collega il controller USB a quell'extcon. Così il controller prende lo stato del cavo dal PMIC invece che dal PHY. La build controlla anche che il DTB compilato contenga `extcon`.

## K22

K21 più `0044` e `0045`: il LED di notifica. Nel PM8921 i tre LED a bassa corrente non si accendono in modo manuale: con la corrente impostata e il modo a 0 restano spenti, provato su R99. Android li fa passare sempre dal generatore di impulsi (LPG), con il rosso sul canale 6, il verde sul 5 e il blu sul 4, cioè i modi PWM3, PWM2 e PWM1. Con `0044` il driver `leds-pm8058` legge la nuova proprietà facoltativa `qcom,lpg-channel`: imposta una volta il canale a uscita costante (511/512 su clock a 32 kHz, senza tabella) e mette il LED nel modo PWM corrispondente. La luminosità resta nei bit della corrente. Con `0045` il device tree del mako descrive i tre LED, limitati a 4 mA come in Android (`max-brightness = <2>`, gradini da 2 mA).

## K23

K22 più `0046`. Con K22 il LED restava spento, anche se i registri del LED e del generatore LPG contenevano i valori previsti. La prova è stata fatta su R100, con luce fissa e lampeggio a schermo spento. Con Android originale il LED funziona: l'ha confermato l'autore. Android accende una luce fissa con una tabella di valori (LUT) che gira in loop al 100 %, sul clock a 19,2 MHz diviso per 5 e per 2^3 (circa 1 ms di periodo), e ogni LED ha la sua zona di tabella (16, 32, 48). Con `0046` il driver fa lo stesso invece di saltare la tabella sul clock a 32 kHz.

## K24

K23 più `0047`–`0050`: lo spegnimento dei core inattivi (power collapse) come modulo. Il device tree dell'APQ8064 descrive già lo stato di riposo `cpu_spc` e le SAW dei core, ma la configurazione di partenza tiene spenti `QCOM_SPM` e il driver cpuidle. In K24 sono moduli (`spm.ko`, `cpuidle-qcom-spm.ko`), così la prova si fa dopo l'avvio con il watchdog attivo: se il telefono si blocca, il watchdog lo riavvia su R98.
- `0047` esporta `cpu_suspend()` e `cpu_resume_arm()`, che servono al driver cpuidle come modulo.
- `0048`: il driver SPM, appena caricato, programmava 1,3 V su ogni core anche senza regolatore descritto. Ora non tocca la tensione se il nodo non ha un figlio `regulator`. Esporta anche `spm_set_low_power_mode()`.
- `0049` permette di compilare il driver cpuidle come modulo.
- `0050` toglie dal device tree del mako i regolatori SAW: senza cpufreq la tensione resta quella del bootloader.

## K25

K24 più `0051` e `0052`: il WFI dei Krait. Sul Nexus 4 un core inattivo esce dal WFI dopo circa 8 µs, senza nessuna interruzione da gestire (tracciato con ftrace), centinaia di migliaia di volte al secondo. Con il solo power collapse il telefono consuma circa 1,4 W in meno: la prova A/B sulla tensione della batteria ha dato 3,913, 3,838 e 3,912 V. Il kernel Android (`msm_arch_idle`) sui Krait con MIDR 0x511f04xx e 0x510f06xx (il nostro è 0x510f06f2) azzera il bit 17 del registro di controllo dell'energia (CP15 op1 7, c15, c0, 5) prima del WFI e lo rimette dopo, con IRQ e FIQ mascherati.
- `0051` lo fa nel ciclo di riposo del kernel (`arm_pm_idle`, file nuovo `arch/arm/mach-qcom/krait-idle.c`).
- `0052` lo fa nello stato WFI del driver cpuidle SPM.

## K26

K25 più `0053` e `0054`: la corrente della batteria. Il driver di carica misura la tensione sulla resistenza da 10 mΩ con il CCADC, attraverso il canale secondario dell'arbitro ADC, come `pm8xxx-ccadc` di Android. Lo zero e il guadagno si misurano sui riferimenti interni (massa e 25 mV) all'avvio e ogni 10 minuti, senza scrivere i registri di taratura. La corrente compare in `current_now` di `pm8921-battery`, positiva in carica.

Con la resistenza interna della cella nel device tree (182 mΩ della cella più 37 mΩ dei contatti, dati di Android), la percentuale toglie la caduta di tensione dovuta alla corrente prima di leggere la tabella OCV: in carica non risulta più gonfiata.

## K27

K26 più `0055`: il driver del watchdog Qualcomm, se compilato nel kernel, si registra a `subsys_initcall` invece che a `device_initcall`. Con `start_at_boot` il watchdog parte così nel primo secondo dell'avvio e non a circa 4,6 s, e anche un blocco nei primi secondi del kernel finisce in un riavvio. Il 16/12 alle 17:54 un avvio dalla RAM (R105 normale) si è fermato prima che partisse il watchdog e il telefono è rimasto irraggiungibile.

## K28

K27 più `0056`–`0058`: la vibrazione. Il motore riceve un PWM dal clock di uso generale 0 sul GPIO 3, a 28,9 kHz (19,2 MHz / 4 / 166); il 50 % significa fermo. L'abilitazione viene dal GPIO 33 del PM8921, l'alimentazione da L16 a 2,8 V, come in Android.
- `0056`: duty cycle del contatore M/N:D nel driver dei clock MSM8960/APQ8064, con l'inversione dell'uscita sopra il 50 % come fa Android.
- `0057`: la frequenza del PWM nella tabella dei clock GP e l'inoltro del duty cycle da `gp0_clk`.
- `0058`: device tree con `clk-pwm` e `pwm-vibrator` (moduli `pwm-clk` e `pwm-vibra`).

Da provare con l'autore presente: L16 alimenta anche l'autofocus delle fotocamere.

## K29

K28 più `0059`, il primo passo verso il CPUFreq: il nodo `krait-cc` nel device tree di APQ8064. Gli HFPLL (PLL9, PLL10, PLL16, PLL17 e PLL12 del GCC) e i mux ausiliari erano già descritti; mancava il controllore che costruisce sopra di loro i clock dei core e della L2.

Il driver è un modulo (`krait-cc`) e all'avvio **non si carica**, quindi nulla cambia. Caricato a mano, stampa la frequenza di ogni core e della L2 e riprogramma gli HFPLL alla stessa frequenza. Non va scaricato. Nessuna tabella OPP e nessuna tensione. Analisi completa in `CPUFREQ-ANALISI-20261216.md` del progetto.

## K30

K29 più `0060`–`0061`: alimentazione del LED di notifica. I driver dei LED del PM8921 prendono l'alimentazione da una sorgente scelta nel blocco del caricatore (`CHG_CNTRL_3`, bit 5:4). Il valore di reset è "massa": i LED restano spenti qualunque cosa contengano i loro registri, ed è per questo che K22/K23 non accendevano niente. Su R95 il registro valeva 0x88, cioè bit 5:4 a 00. Android sceglie la sorgente a 5 V (`LED_SRC_5V`) all'avvio del caricatore; ora lo fa anche il nostro driver, con la proprietà opzionale `qcom,led-source = <2>` nel DT del mako.

È una nuova scrittura in un registro del caricatore: si avvia solo con l'OK dell'autore.

## K31

K30 più `0062`: periodo del PWM della vibrazione corretto. `clk-pwm` chiede al clock `DIV_ROUND_UP(10^9, periodo)` Hz: con 34584 ns sono 28916 Hz, più dei 28915 Hz della voce nella tabella dei clock GP, quindi la ricerca passava alla voce seguente (9,6 MHz, senza contatore M/N) e l'impostazione del duty cycle falliva. Con 34585 ns chiede esattamente 28915 Hz. K28–K30 avevano quindi una vibrazione che non poteva partire.

## K32

K31 più `0063`: `krait-mux-dump`, un modulo di sola lettura che stampa i registri dei mux dei clock della L2 e dei quattro core, ognuno letto sul proprio core, così come li lascia il bootloader. Serve a capire da quale sorgente girano davvero L2 e core prima di riprogrammare qualcosa. `krait-cc` mainline (dalla correzione 8e456411abcb del 2022) e il codice Android di APQ8064 non sono d'accordo su quale ingresso del mux secondario sia l'AUX (PLL8) e quale il bus QSB. Il 13/12 il DTB con `krait-cc` (R58) si era bloccato all'avvio.

## K33

K32 più `0064`–`0066`, preparazione del CPUFreq:
- `0064`: `clk_rcg_get_duty_cycle()` non legge più un registro MD che non esiste (RCG senza contatore M/N): correzione di K28.
- `0065`: `krait-cc`, l'ingresso 0 del mux secondario è il QSB e il 2 l'AUX, come in Android. Misurato sul Nexus 4 con `krait_mux_dump`: CPU1–3 sull'ingresso 0, con l'AUX su PXO a 27 MHz, girano a 532 MHz. La mappa mainline (dalla 8e456411abcb del 2022) era al contrario.
- `0066`: i regolatori SAW di APQ8064 partono da 1,15 V (la tensione dei core secondari all'avvio e dopo il power collapse), non da 1,3 V.

## K34

K33 più `0067`: la GPU sale fino a 320 MHz, prima si fermava a 200. I 450 MHz del DT di APQ8064 vengono da PLL15, che qui non gira, e sono comunque il livello dell'APQ8064AB. Android sul Nexus 4 usa 400, 320, 200, 128 e 27 MHz. Sopra i 325 MHz il codice dei clock di Android chiede vdd_dig "high" (1,15 V), che qui nessuno vota: per ora il massimo è 320 MHz.

## K35

K34 più `0068`–`0069`:
- `0068`: `krait-mux-dump` legge su ogni core anche PMR, AVSCSR e AVSDSCR.
- `0069`: `cpuidle-qcom-spm` salva i registri AVS del Krait prima di ogni power collapse, azzera AVSCSR e li ripristina dopo, come Android (`msm_pm_power_collapse_standalone`). Senza, sul Nexus 4 CPU0 gira al 69 % circa della frequenza del suo HFPLL appena entra in power collapse (918 MHz misurati 631, 1512 misurati 1051). Senza power collapse va a piena velocità, e CPU1–3 non rallentano mai. Il parametro `krait_avs=0` lo spegne a caldo, per confronto.

## K36

K35 più `0070`: la GPU torna a 200 MHz al massimo, con 128 MHz come livello intermedio. A 320 MHz uno shader pesante blocca la GPU (`gpuload`: 16 frame in 9,6 s, poi un ripristino per hangcheck), mentre a 200 MHz lo stesso carico va a 36,6 fps senza errori. Si potrà riprovare quando qualcuno voterà vdd_dig, oppure quando sarà chiaro il problema dei 320 MHz.

## K37

K36 più `0071`–`0072`:
- `0071`: `krait-mux-dump` legge anche CP15 `c15/c0/2`.
- `0072`: dopo ogni power collapse `cpuidle-qcom-spm` azzera il bit 10 di quel registro, come fa Android su tutti i Krait (`msm_pm_collapse` in `idle-v7.S`). Il motivo: con K35 (AVS) e con il SAW a 1,15 V, CPU0 restava comunque al 69 %. Il parametro `krait_pc_fixup=0` lo spegne a caldo.

## K38

K37 più `0073`: **la vera correzione del rallentamento di CPU0.** Il bootloader lascia il registro di controllo dell'alimentazione di CPU0 (KPSS ACC `APCS_CPU_PWR_CTL`) a 0x80, senza PLL_CLAMP. `platsmp`, come Android, lascia invece i core secondari a 0x180. Senza quel bit, dopo il primo power collapse CPU0 resta al 69 % della frequenza del suo HFPLL fino al riavvio. Impostato a mano il 17/12 alle 03:30: 916,9 MHz su 918, stabile per oltre mille power collapse. Ora `cpuidle-qcom-spm` lo imposta su ogni core Krait prima di abilitare il power collapse. Le modifiche di K35 (AVS) e K37 (`c15/c0/2`) restano: non erano la causa, ma ricalcano quello che fa Android.

## K39

K38 più `0074`–`0075`: **la GPU arriva a 320 MHz.**
- `0074`: al probe l'MMCC scrive `GFX3D_CC` come Android (`reg_init()`, `rmwreg(0xC0FF0000, GFX3D_CC_REG, 0xE0FF0010)`). Così le memorie del core grafico restano alimentate, periferia compresa, quando il clock è fermo, con i ritardi di sospensione e risveglio al massimo. Il bootloader lascia a 0 il bit 30 (periferia) e la GPU si bloccava da 266 MHz in su, con la stessa vdd_dig di Android. Il 18/12, con quel bit scritto a mano: 266 MHz a 48,7 fps e 320 MHz a 58,3 fps, nessun hangcheck in 60 s. 400 MHz si blocca ancora.
- `0075`: livelli GPU del mako a 320, 200, 128 e 27 MHz (i livelli di Android, senza i 400).

## K40

K39 più `0076`: i bit di reset dei contatori M/N di `gfx3d_src` passano da 25/24 (copiati da `gfx2d0_src`) a 23/22, quelli di Android (`bmnd_info_gfx3d`). Su tutti gli altri clock a doppio banco mainline e Android coincidono. Con K39 la GPU a 266 e 320 MHz andava, a ogni ripresa dalla sospensione, o perfettamente o con un blocco ogni 2 s fino alla ripresa successiva: è il comportamento di un contatore M/N che riparte da uno stato casuale.

## K41

K40 più `0077`: in `configure_bank()` il reset del contatore M/N del banco riprogrammato si rilascia dopo aver scritto il suo divisore e la sua sorgente, non prima. È l'ordine di Android (`set_rate_mnd_banked()`). Con K40 la GPU a 266 MHz andava pulita in 8 corse su 8, a 320 MHz in 5 su 8: le altre si bloccavano per tutta la corsa.

## K42

K41 più `0078`: la GPU del mako torna a 200 MHz al massimo, ma le correzioni dei clock K39–K41 restano. Prove del 18/12 (`gpu-resist.sh`, corse da 30 s separate da una sospensione della GPU):
- K40: 266 MHz 8 corse pulite su 8, 320 MHz 5 su 8, 400 MHz 1 su 3 (69,7 fps).
- K41: 320 MHz 6 su 8, 400 MHz 0 su 8; con il DT a 320 MHz di massimo 5 su 8; 266 MHz con le prime 2 corse dopo l'avvio bloccate e le 8 seguenti pulite.

Quando una corsa si guasta, si blocca dall'inizio alla fine; succede soprattutto subito dopo l'avvio o un cambio di frequenza. La causa è ancora da capire.

## K43

K42 più `0079`: `__flush_iotlb_range()` del driver `msm_iommu` faceva avanzare l'indirizzo dentro il ciclo dei contesti senza riportarlo all'inizio. Solo il primo contesto della prima IOMMU invalidava l'intervallo giusto; gli altri invalidavano quello subito dopo. La GPU dell'APQ8064 passa da due IOMMU (gfx3d e gfx3d1, una per porta AXI), quindi la seconda teneva traduzioni vecchie della prima pagina di ogni buffer liberato, e dopo una mappatura non invalidava nulla del nuovo intervallo. Un buffer nuovo allo stesso indirizzo poteva così finire, dalla seconda porta, sulla pagina fisica vecchia.

Sintomo sul Nexus 4 (19/12, R119 a 320 MHz): blocchi che restano legati al processo. Ogni recupero si blocca allo stesso punto, con gli stessi contatori; il processo successivo può andare pulito. I registri dei clock sono identici nelle corse buone e in quelle guaste.

## K44

K43 più `0080`: `a3xx_submit()` chiude ogni invio con la scrittura fittizia `CP_SET_CONSTANT` su `HLSQ_CL_KERNEL_GROUP_X` "per forzare il passaggio di contesto" (context rollover), come fa kgsl. Mainline la teneva sotto `#if 0`. È una prova: la GPU del Nexus 4 si blocca con HLSQ, VFD, VPC e PC occupati, più spesso quando due processi inviano lavoro a turno e sopra i 200 MHz.

## K45

K42 più `0081`; `0079` e `0080` (le prove K43 e K44) passano in `patches-prove/` e non vengono applicate.

`0081` corregge l'attesa del flush dell'mdp4. Il "vblank" del crtc mdp4 è l'interrupt di fine DMA. In circa un commit su sei i bit di `OVERLAY_FLUSH` si azzerano poco dopo, in mediana 0,07 ms. `mdp4_crtc_wait_for_flush_done()` si svegliava con l'interrupt, li trovava ancora alzati e dormiva fino all'interrupt successivo, 17,5 ms dopo. Il commit seguente aspettava dietro a questo e un fotogramma pronto restava a schermo un vblank in più (dal 16 al 22 % dei commit nelle animazioni). Ora, dopo ogni interrupt, se i bit sono ancora alzati li ricontrolla per al massimo 1 ms prima di tornare a dormire. Misura: `tools/flushwatch` (sola lettura del registro, accanto a ftrace) nel repository di Project Nexus.

## K46

K45 più `0082` e `0083`.

- `0082`: ogni IOMMU dell'APQ8064 ha due interrupt di contesto, prima quello sicuro e poi quello non sicuro. Il driver ascoltava quello sicuro e ci mandava gli errori (`IRPTNDX` 0). Sul Nexus 4 quelle linee appartengono a TrustZone: Linux le abilita, ma `GICD_ISENABLER` le rilegge spente (SPI 61, 63, 69, 210). Quindi nessun errore di pagina arrivava a Linux, e il contesto, impostato per fermarsi sull'errore (`CFCFG` = 1), teneva fermo l'accesso della GPU o dell'MDP per sempre. Ora il driver usa l'interrupt non sicuro (`IRPTNDX` 1), come Android, e il gestore registra l'errore, cancella `FSR` e chiude l'accesso fermo con `RESUME`.
- `0083`: il pannello LGIT mandava "display off" e "sleep in" da `.unprepare`, quando il flusso video è già fermo. Alla sospensione l'host DSI aspettava invano la fine di un fotogramma e il comando andava in timeout, saltando la sequenza di standby LG. Ora la sequenza è in `.disable`.

## K47 (prova)

K46 senza `0077`, spostata in `patches-prove/`. Serve a provare se i rari blocchi nei primi 5 s di avvio, visti solo con K42 e successivi (circa 3 avvii su 19, contro 0 su 8 con K38), vengono dal nuovo ordine del cambio di banco degli RCG. Quell'ordine vale anche per il clock del display, che all'avvio viene riprogrammato mentre mostra ancora lo splash del bootloader. Da non installare.

Risultato (19/12): senza `0077` i blocchi della GPU sotto carico peggiorano (32 corse pulite su 96, contro 83 su 132 con K46). Nessun blocco nei primi secondi su 8 avvii, ma con il power collapse e il CPUFreq spenti in tutti quegli avvii (flag `cheip-cpuidle-off` lasciato da un blocco precedente), quindi il confronto sui blocchi all'avvio non vale. `0077` torna in `patches/`.

## K48

K46 (con `0077`) più `0084`: il WCN3660 non scansiona più il canale 144, arrivato con l'802.11ac. Il firmware (API 1.4.1.2) rispondeva START_SCAN con MEM_FAIL, quindi a ogni scansione software, circa ogni 42 s, compariva nel log "hal_start_scan response failed err=5" e si perdeva un passaggio di ascolto. Il canale resta per il WCN3680.

## K49

K48 più `0085`: wcn36xx ricorda che lo scan offload del firmware non risponde. Il firmware del WCN3660 dichiara SCAN_OFFLOAD ma non risponde mai a UPDATE_CHANNEL_LIST (req 208). Il driver passava alla scansione software e toglieva la capacità, ma lo scambio delle capacità la rimette a ogni avvio dell'interfaccia. NetworkManager la riavvia dopo la prima scansione (MAC casuale), quindi una scansione successiva poteva aspettare altri 10 s con l'HAL bloccato: una o due attese per avvio, e la prima connessione arrivava ~10 s dopo. Ora il guasto resta in `struct wcn36xx` finché il driver è caricato; la prima richiesta va comunque in timeout una volta.

## K50

K49 più `0086`: parametro `scan_offload` di wcn36xx (predefinito 1, nessun cambiamento). Con `scan_offload=0` la capacità SCAN_OFFLOAD viene tolta subito dopo lo scambio delle capacità, quindi mac80211 scansiona in software dalla prima volta e non resta neanche il primo timeout di 10 s della req 208. L'init del Nexus 4 lo passa a `insmod`.

## Congelato su R133 (20/12/2026)

Il lavoro sul Nexus 4 è fermo, con K50 nell'immagine R133 installata sul telefono. Cosa funziona, cosa serve e come reinstallarla: [`congelato-R133/README.md`](congelato-R133/README.md). Gli artefatti di K50 e il DTB di R133 restano nella release [`mako-r133-congelato`](https://github.com/pushr97/cheip-os/releases/tag/mako-r133-congelato).

## K65 (22/12/2026 mattina)

K64 più `0107`: CAMCLK2, il clock della fotocamera anteriore, segnala il suo stato nel bit 31, come in `clock-8960.c` di Android. Il driver aveva il 16, quello di CAMCLK1, e con K63 l'accensione falliva con `-EBUSY`.

## K64 (22/12/2026 mattina)

K63 più due patch per i moduli di prova; il resto è uguale.
- `0105`: il driver del codec legge il chip ID anche quando si collega a un codec già annunciato. Con `qcom-ctrl` l'annuncio arriva sempre mentre il driver non è collegato, quindi `device_status()` non veniva mai chiamata.
- `0106`: la scansione della fotocamera salta `0x0c`, il motorino dell'autofocus: dopo la lettura di un byte tiene SDA bassa finché non si toglie corrente.

Provato K63: la fotocamera posteriore risponde (`0x0111`, IMX111) e MCLK esce a 24 MHz. Sullo SLIMbus risultano presenti sia `217:50` sia `217:60`; il codec, come dice LG, è `217:60`. Chi sia `217:50` non è ancora noto.

## K63 (22/12/2026 mattina)

K61 (quindi `0090` e `0094` come in K58, il kernel installato) più cinque patch.
- `0100`, `0101`: audio. Il codec WCD9310 si annuncia sullo SLIMbus come `217:50`; il registro di slew si mappa senza riservarlo, perché sta nel TLMM.
- `0102`: MCLK0 è la funzione 1 del GPIO 5, come in LG. La tabella del pinctrl diceva 2 e il clock non arrivava al pin.
- `0103`: `clk_set_rate()` sui clock delle fotocamere ora arriva alla sorgente. Prima tornava 0 e restavano i 27 MHz del quarzo.
- `0104`: il modulo di prova accende il mux I²C della fotocamera come LG (parametro `mux`), misura SDA, SCL e MCLK a ogni passo e spegne tutto al primo blocco del bus.

Perché: con K59 la fotocamera posteriore si è accesa, ma SDA è rimasta bassa e ogni indirizzo scadeva per tempo.

## K62 (22/12/2026 notte, prova)

K61 senza `0090` (clock dell'immagine ereditata tenuti fino al primo CRTC), e con `0094` cambiata: al probe DMA_P passa all'overlay mentre l'uscita del bootloader gira, poi i clock AHB e AXI si rilasciano come nella `0006` originale, ormai a bus fermo.
- Serve a capire chi blocca il CRTC sul blu dopo circa 25 spegnimenti veri del pannello. K58: 2 serie su 2. K51: 0 su 43 cicli. K52 (`0088`): 0 su 60. K54 (`0088` + `0090`): 0 su 35, ma rallentato dalla tempesta di fault.
- Va provata anche contro il blocco a 2,5 s, con una serie di avvii.
- Esito: 40 avvii su 40 e 58 cicli del pannello senza blu, poi il telefono si è bloccato del tutto alla riaccensione del giro 59. Per ora non sostituisce `0090` + `0094`.

## K61 (22/12/2026 notte)

K60 più `0099`. Provato K60: con la pausa su `CHG_EN` la corrente della batteria resta a 0 ± 3 mA, quindi il telefono è alimentato dall'USB. Però la batteria resta dov'era: collegato al 98 % con un limite del 70 %, non scende mai. Con `0099`, se la pausa comincia più di 3 punti sopra la soglia, si mette anche `CHG_CHARGE_DIS` e il telefono va a batteria fino alla soglia (stato `Discharging`); da lì resta fermo sull'USB.

## K60 (22/12/2026 notte)

K59 più `0098`. Il limite di carica di `0095` sospendeva con `CHG_CHARGE_DIS`, e il telefono passava a batteria anche con il cavo attaccato: da −230 a −400 mA, dal 97 al 93 % in un minuto. Ora la pausa usa `CHG_EN` (ricarica automatica spenta), come il driver di LG a fine carica (`pm_chg_auto_enable(chip, 0)`), e il telefono dovrebbe restare sull'USB. La sospensione per temperatura resta su `CHG_CHARGE_DIS`.

## K59 (22/12/2026 notte)

K58 più tre patch e due moduli di prova:
- `0095`: **limite di carica** nel caricatore PM8921, con `charge_control_start_threshold` e `charge_control_end_threshold` sulla batteria.
  - La ricarica si sospende alla soglia alta e riprende a quella bassa; ogni stato dura almeno 10 minuti, perché la capacità si stima dalla tensione.
  - Una soglia alta di 100, il valore predefinito, vuol dire nessun limite.
  - La sospensione per temperatura e quella per il limite passano da un'unica funzione, così nessuna delle due toglie la pausa dell'altra.
- `0096`: **`nexus-camera-prova`**, modulo di prova.
  - Accende un modulo fotocamera come fa il kernel di LG (vdig, vio, vana, vaf, reset, MCLK a 24 MHz) solo quando si scrive in `accesa`.
  - Poi scansiona il bus I²C della fotocamera in sola lettura e legge l'ID del sensore agli indirizzi tipici.
- `0097`: pinctrl dell'APQ8064.
  - La lista dei gruppi di `cam_mclk` era `"gpio4" "gpio5"` senza virgola, cioè un solo gruppo `gpio4gpio5`: la funzione non era assegnabile da DT.
  - Corretta, e aggiunto il GPIO 2 (MCLK2 della fotocamera anteriore, funzione 4 secondo LG).
- Moduli: `VIDEO_LM3560` (flash LED LM3559) e `NEXUS_CAMERA_PROVA`. Nessuno dei due viene caricato all'avvio.

## K58 (21/12/2026 notte)

K54 più `0094`, senza le diagnostiche di K55-K57 (`0091`-`0093` tolte).
- `0094`: al probe, finché l'uscita del bootloader gira ancora, `mdp4` sposta DMA_P sull'uscita dell'overlay senza pipe (come fa il CRTC), fa il flush e aspetta due frame.
- K57 ha misurato perché serve proprio lì: al probe ci sono vsync e DMA_P done (`0x90`), e dopo il passaggio il flush torna a 0. Al bind invece non arriva nessun vsync, pur con `DSI_ENABLE=1`: per questo il tentativo di K56 dentro `mdp4_kms_init` non si agganciava.
- Con K57: zero fault dell'IOMMU e nessun underrun.
- Insieme a `0090` (clock dell'immagine ereditata tenuti fino al primo CRTC) toglie il blocco del bus a 2,5 s senza la tempesta di fault di K54.

## K57 (21/12/2026 sera, diagnostica)

K56 più `0093`, temporanea. In K56 lo spostamento di DMA_P sull'overlay dentro `mdp4_kms_init` non si è agganciato: il primo frame leggeva ancora `0x88b00000`. `0093` lo fa al probe, dove l'uscita del bootloader è sicuramente in funzione, e stampa lo stato grezzo degli interrupt (vsync) di 40 ms prima e dopo, e al bind.

## K56 (21/12/2026 sera, con la diagnostica di K55)

K55 più `0092`. Il dump di K55 mostra come lavora il bootloader: legge l'immagine con **DMA_P in modo diretto** dal suo framebuffer (base `0x88b00000`, stride `0x900`, OVLP0 cfg `0x0b`, nessuna pipe).
- DMA_P e overlay si agganciano solo al vsync di un'uscita accesa. `mdp4_kms_init` invece spegne l'uscita prima di collegare l'IOMMU.
- Così il primo frame dopo l'accensione del CRTC legge ancora `0x88b00000` attraverso l'IOMMU, va in fault e resta in stallo.
- `0092`: con l'uscita del bootloader ancora accesa, DMA_P passa all'uscita dell'overlay senza pipe (come fa il CRTC), poi flush e due frame di attesa prima di spegnere.

## K55 (21/12/2026 sera, diagnostica)

K54 più `0091`, **temporanea**. Con i clock ereditati tenuti accesi (K54) il blocco a 2,5 s non c'è più, ma l'IOMMU dell'MDP (porta 0) va in fault: prima sul framebuffer del bootloader (`0x88b00000`), poi per sempre su una transazione ferma a IOVA `0x780`, circa 57000 fault al secondo. `0091` stampa i registri dell'uscita (`traccia mdp4 …`) al probe, prima dell'IOMMU, intorno a `hw_init` e alla prima accensione del CRTC, per vedere quale motore continua a leggere.

## K54 (21/12/2026 sera)

K52 più `0090`, senza la traccia di K53: `mdp4` tiene accesi **tutti** i clock dell'immagine ereditata dal bootloader, AXI compreso, fino alla prima accensione del CRTC.
- La traccia di K53 ha catturato 3 arresti su 3, in 31 avvii (4 fermi): tutti si fermano in `clk_disable_unprepare(axi_clk)`, dentro `mdp4_inherited_display_clocks_get` (patch `0006`). Era il primo vero spegnimento di `MDP_AXI_CLK`, a 2,5 s, mentre l'MDP leggeva ancora l'immagine del bootloader.
- Ogni tanto il bus multimediale si bloccava e con lui tutto il SoC: nessun panic, nessun avviso RCU, poi il watchdog.
- Ora, se l'immagine ereditata c'è, i quattro clock restano presi e li rilascia la prima accensione del CRTC, dopo aver preso i suoi.

## K53 (21/12/2026 sera, diagnostica)

K52 più `0089`, **temporanea**: punti di traccia nel passaggio dei clock del display ereditati dal bootloader (`mdp4_inherited_display_clocks_get`, patch `0006`).
- Con R137 (K51) 2 avvii su 20 si sono fermati di colpo a 2,46 s, subito dopo la riga `mdp4 … (id=vdd)`: nessun panic, nessun avviso di stallo RCU, poi il watchdog dopo 30 s. È il segno di un bus bloccato.
- Lì `mdp4` accende i clock dell'MDP, legge tre registri e rispegne AHB e AXI mentre l'MDP sta ancora mostrando l'immagine del bootloader. Le righe `traccia mdp4:` dicono quale passo non torna. Va tolta quando lo sappiamo.

## K52 (21/12/2026 sera)

K51 più `0088`: il driver del pannello accende e spegne da sé VCI e IOVCC, nell'ordine del kernel LG.
- In Android (`board-mako-regulator.c`, `board-mako-display.c`) L8 è la VCI del pannello, LVS6 la sua IOVCC, LVS7 l'I/O del controller e del PHY DSI. Il pannello si accende con VCI, 100 µs, IOVCC, 100 µs, poi il reset viene rilasciato 2 ms dopo; si spegne con reset basso, 100 µs, IOVCC spenta, 100 µs, VCI spenta.
- Il DT mainline del mako dava L8 e LVS6 all'host e al PHY DSI: il PHY accendeva IOVCC prima di VCI e la spegneva dopo. Candidato per il pannello che, spento e riacceso davvero, resta bianco per qualche secondo.
- Alimentazioni `vci` e `iovcc` facoltative: con il DT vecchio sono fittizie e non cambia niente. Il DT nuovo (host e PHY su LVS7 come sul Nexus 7 flo, `regulator-allow-set-load` su L2 e L8) è nel repository del progetto, `cpufreq-bozza/mako-pannello.dtsi`.

## K51 (21/12/2026, lavoro ripreso)

K50 più `0087`: mmci non invia più un descrittore DMA già liberato dopo un errore di trasferimento.
- `mmci_dmae_error()` chiude il canale, e con virt-dma (il BAM della variante DML Qualcomm) così libera anche il descrittore che `pre_request` aveva già preparato per la richiesta successiva. `next_data` continuava a puntarlo.
- Sul Nexus 4 succedeva circa un avvio su venti: un errore DMA della eMMC nell'istante in cui `krait_cc` cambia il clock della L2. Seguivano oops in `vchan_tx_submit` (`LIST_POISON`), panic e riavvio. Catturato con ramoops a 0x88700000 (R136).
- Ora il descrittore successivo viene dimenticato e rifatto, e la richiesta fallita la ripete il livello a blocchi.
