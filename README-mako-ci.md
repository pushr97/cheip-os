# Project Mako – Mainline Kernel CI (experimental)

Initial configuration derived from the supplied Alpine ARMv7 config.
This is a standalone upstream Linux kernel build, not an Alpine APK or
a bootable Android image. No device is flashed by the workflow.
The kernel.org source tarball and stable patch are checked against SHA-512
values from the supplied APKBUILD. The Alpine-specific patches are not
included in this first standalone CI experiment.

The workflow resolves both original and target configurations with the
same toolchain, reports active built-in/module counts and verifies key
Kconfig values before attempting compilation. It produces zImage,
the Nexus 4 DTB, zImage-dtb, and matching modules. The exact reduction
and hardware functionality are unknown until CI and device tests.
BTF and latent entropy are disabled for the initial experiment.
Do not install these modules with the previous kernel. The initramfs
and boot.img must be rebuilt from matching files before any boot test.

## Install into the existing fork

From the repository, on a dedicated branch `mako-kernel-ci`, copy the
`mako-kernel/` directory and `.github/workflows/mako-kernel.yml`.
Commit and push only these files. Enable GitHub Actions for the fork
if necessary. The first push to that branch triggers the workflow.
Manual workflow_dispatch generally requires the workflow on the default
branch; no merge to main is necessary for the push trigger.

## Next steps

Inspect config-report.txt, config-diff.txt and build.log. If Kconfig
drops a required option, resolve its dependencies before proceeding.
After a successful build, review the DTS's enabled nodes and verify
the module release, initramfs, image header and bootloader compatibility.
