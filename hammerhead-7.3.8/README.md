# Project Nexus: Hammerhead (Nexus 5), kernel Linux 7.3.8

Kernel del Nexus 5 (LG D820/D821, MSM8974), costruito solo qui su GitHub Actions,
come quelli del Nexus 4 nel ramo `mako-7.3.8`.

- `build.sh`: Linux 7.3.8 ufficiale (commit fissato), patch in `patches/`,
  configurazione di Nura `linux-postmarketos-qcom-msm8974` 6.16.12
  (`nura-6.16.12.config`) portata al 7.3.8 con `olddefconfig`.
  Produce `zImage`, `hammerhead.dtb`, `zImage-dtb` e i moduli.
- `lk2nd.sh`: lk2nd 23.1, variante `lg-hammerhead`, come la compila Nura.
  Si avvia in RAM dal bootloader originale e da lì avvia il nostro kernel.

## Revisioni

| Kernel | Cosa cambia |
|---|---|
| H1 | Primo kernel: configurazione di Nura, ramoops nel device tree, driver `msm` come modulo, IOMMU Qualcomm attiva, moduli decompressi dal kernel |
| H2 | IOMMU dello schermo nel device tree (solo il contesto non sicuro `mdp_0`, dalla RFC di Brian Masney del 2020), `driver_managed_dma` per arm32 (dalla serie del Nexus 4) e per mdp5, watchdog Qualcomm, rilevatori di blocco, modalità di riavvio (`reboot bootloader`) |
| H3 | SMMU della GPU descritta per il driver generico `arm-smmu` (modulo, da caricare a mano), GPU accesa nel device tree, `driver_managed_dma` per adreno (dalla serie del Nexus 4). Sperimentale |
| H4 | Come H3, più il clock del core della GPU (`OXILI_GFX3D_CLK`, avviato a 27 MHz) sulla SMMU della GPU: in H3 la prima lettura dei suoi registri resettava il telefono. Sperimentale |
| H5 | Come H4, più la disposizione delle SMMU Qualcomm v1 per quella della GPU (compatibile `qcom,msm8974-smmu-v1`): i banchi di contesto stanno a +0x8000, non a +0x4000 come direbbe il registro ID1. Sperimentale |
| H6 | Come H5, più tre adattamenti della SMMU della GPU presi dal driver di Google: niente AFE nel contesto (con AFE la GPU si bloccava su un fault di access flag), fault sull'interrupt di indice 1, SMMU sempre accesa dopo il probe (il risveglio resetta il telefono). Con H5 e questi valori scritti a mano la GPU ha eseguito il primo comando. Sperimentale |
| H7 | Come H6, più i due contesti sicuri della IOMMU dello schermo (come nella RFC di Masney): senza, qcom_iommu salta l'inizializzazione delle tabelle sicure e il controller dello schermo legge i suoi indirizzi virtuali come fisici (il pannello mostrava la RAM da 0x2000). Più il parametro `qcom_iommu.no_afe` per le prove. Sperimentale |
| H8 | Come H7, più il parametro `qcom_iommu.v7s` (tabelle short-descriptor, come il kernel di Google per l'8974): con H7 lo schermo passa finalmente dalla IOMMU, ma con le tabelle LPAE prende un fault di access flag alla prima pagina, con o senza AFE. Sperimentale |
| H9 | Come H8, più il parametro `msm.smp_nlines`: con H8 (`qcom_iommu.v7s=1 qcom_iommu.no_afe=1`) lo schermo mostra finalmente l'immagine, ma una riga ogni 16 è spostata a sinistra; si prova se dipende dal margine di lettura del controller. Sperimentale |
| H10 | Come H9, più pagine grandi per lo schermo: con `qcom_iommu.v7s=1` la IOMMU dello schermo accetta 64K/1M/16M, e `msm.scanout_64k=1` alloca i buffer dello schermo a blocchi da 64 KiB, allineati. Su H9 le righe sbagliate erano esattamente quelle che toccano due pagine da 4 KiB nuove (provato cambiando il passo). Sperimentale |
| H11 | Come H10, più `msm.scanout_1m`: buffer dello schermo a sezioni da 1 MB. Con H10 le righe spostate sono sparite, restano piccoli difetti esattamente sui confini delle pagine da 64 KiB (diagonali sullo schermo). Sperimentale |
| H12 | Come H11, ma senza parametri sulla riga di comando: per `qcom,msm8974-iommu` qcom_iommu usa da sé tabelle v7s senza AFE, e mdp5 accende da sé i buffer dello schermo a sezioni da 1 MB quando trova l'MDP dell'8974 (con H11 l'autore ha visto il quadro perfetto). Sperimentale |
| H13 | Come H12, più la batteria: nodo `simple-battery` con i valori di carica di Google (4352 mV, 1600 mA, fine carica 128 mA, precarica 256 mA; prima il bq24192 restava ai suoi 4208 mV e 2048 mA e diceva "carica completa" al 90 %) e la scala della percentuale del max17048 di Google (97,0 % = 100 %) |
| H14 | Come H13, più l'audio: SLIMbus (controllore NGD e BAM), servizi audio dell'ADSP (APR, q6asm/q6adm/q6afe), clock del PM8941 per il codec, driver nuovo per il codec WCD9320 "Taiko" (altoparlante, capsula, cuffie, tre microfoni) e nodo della scheda audio "Nexus 5" |
| H15 | Come H14, con l'audio che funziona: in H14 il codec non si presentava, perché il divisore di clock del PM8941 aveva lo stesso nome del clock dell'RPM. Corretti anche il piedino del clock (GPIO 15, restava in ingresso), un canale SLIMbus per porta e i canali del DSP separati per suonare e registrare. Provato in RAM: altoparlante, capsula, due microfoni |
| H16 | Come H15, più le fotocamere: bus CCI, ricevitore CAMSS dell'MSM8974 (3 CSIPHY, 3 CSID, ISPIF, VFE0; memoria contigua, senza IOMMU), driver nuovo per la posteriore Sony IMX179, frontale MT9M114, motore dell'obiettivo (DW9714). Più l'indirizzo di fabbrica del Bluetooth riconosciuto come non valido. Provato in RAM con i moduli compilati a parte: foto da 8 megapixel complete, fuoco, frontale |
| H17 | Come H16, più la velocità del processore: PLL dei core (HFPLL), controllore dei clock Krait (modulo), gradini e tensioni di fabbrica da 300 a 2265,6 MHz per ogni tipo di chip, tensione dei core tramite il SAW della L2, sensori di temperatura (prima non partivano) e rallentamento a 75 °C. Più due correzioni alle fotocamere: reset più lungo per la frontale e ripartenza dopo un avvio fallito. Da provare |
| H18 | Come H17, più il watchdog del PMIC (quello del processore scade senza riavviare il telefono) e il gradino di fabbrica della GPU a 450 MHz. Compilato per la velocità e non per lo spazio, senza i controlli di prelazione, come il Mako. Da provare |
| H19 | Come H18, più l'NFC (BCM20791, il driver del Mako) e i moduli di rete per Android in Waydroid. Da provare |
| H20 | Come H19, con la correzione dei PLL dei core (0055) e senza il watchdog del PMIC, che sul PM8941 non scatta. Provato in RAM il 29/12: velocità variabile dall'avvio |
| H21 | Come H20, più la tensione del bootloader rimessa ai core prima di ogni riavvio (0056). Provato in RAM il 29/12 |
| H22 | Come H21, con l'NFC che si accende (0057) e il sensore di movimento trovato al primo colpo (0058). Installato il 29/12 con HN12 |
| H23 | Come H22, con lo schermo che si può spegnere davvero e riaccendere: la IOMMU dello schermo (0060) e il controllore (0061) tornano come prima dopo essere rimasti senza corrente, e il pannello dorme (driver nuovo, 0062). Più la corrente della batteria misurata dal PM8941 (0059). Da provare |
| H24 | Come H23, con la sospensione profonda: a telefono addormentato si spengono la cache L2, il cristallo e i bus (0067), e schermo, Wi-Fi, sensori e RPM la attraversano (0063-0066, 0068). Provato in RAM il 29/12: dorme e si sveglia dall'orologio, ma con il tocco spento passano 0,5 A nel pannello |
| H25 | Come H24, con tocco e sensori sempre alimentati nel sonno (0069) e l'alimentatore dei core a una fase, a impulsi, mentre tutto dorme (0070). Provato in RAM: 42 mA nel sonno, e la fase unica non cambia niente, quindi tolta |
| H26 | Come H25 senza la fase unica. I ±5 V del pannello spenti mentre dorme, −13 mA (0070); GPU e schermo chiedono i bus veloci solo da accesi (0071, 0072); i core chiedono la loro parte di memoria, coi livelli di Google (0073). Provato in RAM: i core restano senza velocità variabile, perché nel driver dei bus manca il collegamento fra loro e la memoria |
| H27 | H26 con quel collegamento (0073; i livelli diventano 0074). Superato da H28 prima di provarlo |
| H28 | H27 senza ripetere all'RPM le richieste che non cambiano (0075): la GPU ora ne fa a ogni risveglio e i core a ogni cambio di velocità. Provato in RAM: 25-27 mA nel sonno, 132-139 da sveglio al buio, 100 sospensioni su 100 |
| H29 | La GPU con due programmi insieme (Android in Waydroid): i buffer condivisi restano mappati fino all'ultimo che li usa (0076, dal Nexus 4) e la GPU riparte da capo a ogni risveglio (0077): prima si bloccava 4-8 volte al minuto. Provato in RAM: Android senza blocchi, ma nero dopo un sonno profondo |
| H30 | L'OCMEM torna alla GPU dopo il sonno profondo (0078): TrustZone dimenticava la concessione, e tutto quello che la GPU disegna a piastrelle (Android) restava nero. Provato in RAM: Android disegna dopo 21 sonni, nove app |
| H31 | Se la GPU si blocca, prima di azzerarla si ferma la sua porta di memoria (0079): altrimenti il telefono non torna più al sonno profondo fino al riavvio. Lo rende raro, non impossibile. Provato in RAM: 28-30 mA nel sonno, nove app Android, 57 fotogrammi al secondo |
| H32 | Alla fine di un suono si tolgono i canali dal SLIMbus (0080): prima il processore audio restava sveglio fino al riavvio, e con lui tutto il telefono. Provato in RAM con H33 |
| H33 | Il tasto d'accensione conta come risveglio (0081): premuto mentre il telefono si addormenta non va perso. Provato in RAM: 26-29 mA nel sonno, anche dopo un suono |
| H34 | Il firmware del Wi-Fi (BCM4339) non cade più a ogni ricollegamento: la chiave gli arriva in esadecimale (0082); se cade per altri motivi il driver se ne accorge e riavvia il chip (0083). Prima il Wi-Fi restava morto fino al riavvio del telefono. Provato in RAM (HN14): 30 ricollegamenti su 30, di nuovo in rete 9-10 s dopo un arresto provocato, un sonno con il Wi-Fi collegato |
| H35 | Flash della fotocamera e torcia (0084: due LED del PM8941, correnti di Google), rilevamento delle cuffie con il filo e dei loro tasti (0085, chip MAX1462x), un canale audio per le cuffie (0086). Provato in RAM (HN15): torcia e lampo accesi e spenti nei tempi giusti, spinotto simulato a tre e quattro poli con un tasto, due toni separati sui due canali, sonno a 27-33 mA con il modem acceso. Cuffie vere e luce del lampo su una foto: non ancora |

Il primo obiettivo di H2 è il driver `msm` che parte con la IOMMU: col 7.3 senza IOMMU si ferma.
