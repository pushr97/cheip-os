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

Lo schermo con il driver `msm` non parte ancora: nel 7.3 vuole una IOMMU che il device tree
non descrive. Il primo obiettivo è la rete USB e SSH.
