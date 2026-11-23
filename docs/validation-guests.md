# Validation guests

Keep downloaded images, extracted boot files and guest output under
`/tmp/meh-build`. Check downloaded release files against the checksums or signed
manifests published beside them. On Apple silicon, the ARM64 guests below use
`qemu-system-aarch64 -M virt -accel hvf -cpu host`. AMD64 guests on that host use
`qemu-system-x86_64 -accel tcg -cpu max`. With headless QEMU, use
`-display none -monitor none -serial stdio -nic none`. Allow about 6 GiB per
guest for a full compiler self-build.

## NetBSD 11.1

**ARM64.** Download `NetBSD-11.1-evbarm-aarch64.iso` from the
[NetBSD 11.1 image directory](https://cdn.netbsd.org/pub/NetBSD/images/11.1/).
This exact ISO reached the installer over the serial console on Apple silicon.
Use QEMU's `edk2-aarch64-code.fd` firmware and attach the ISO as a SCSI CD with
`bootindex=1`.

```sh
qemu-system-aarch64 -M virt -accel hvf -cpu host -m 1024 -smp 2 \
    -display none -monitor none -serial stdio -nic none \
    -bios "$(brew --prefix qemu)/share/qemu/edk2-aarch64-code.fd" \
    -device virtio-scsi-device \
    -drive if=none,id=bootcd,format=raw,readonly=on,file=NetBSD-11.1-evbarm-aarch64.iso \
    -device scsi-cd,drive=bootcd,bootindex=1
```

Choose **Installation messages in English**, then **Utility menu** and **Run
/bin/sh**. Add a second `-drive` and `scsi-cd` pair with a distinct ID for a
read-only test payload. The second CD appeared as `/dev/cd1a` and mounted with
`mount -t cd9660 /dev/cd1a /mnt`. Both shared and embedded Meh programmes ran
from a payload containing their matching libraries.

**AMD64.** Start from `NetBSD-11.1-amd64.iso` in the same image directory. The
headless boot check used a local BIOS CD configured to use `com0` and select
single-user boot. With the public ISO, open the QEMU display, drop to the
boot prompt, enter `consdev com0`, then enter `boot -s` on the serial console.
For repeatable headless boots, set `consdev=com0` in `boot.cfg` and select a
single-user menu entry by default. The payload CD again appeared as
`/dev/cd1a`. [NetBSD boot.cfg(5)](https://man.netbsd.org/boot.cfg.5)

## FreeBSD 15.1

- **AMD64.** Use `FreeBSD-15.1-RELEASE-amd64-bootonly.iso` for quick tests. A
  smaller, headless test ISO can be built from `base.txz` and `kernel.txz` from
  the release sets. The minimal CD used `boot/cdboot` for BIOS boot, `-h` in
  `/boot.config`, and `console="comconsole"`, `boot_single="YES"` and
  `vfs.root.mountfrom="cd9660:/dev/cd0"` in `/boot/loader.conf`. Attach the
  payload as a second CD and mount `/dev/cd1`.
  [FreeBSD images](https://download.freebsd.org/releases/ISO-IMAGES/15.1/)
  · [AMD64 release sets](https://download.freebsd.org/releases/amd64/amd64/15.1-RELEASE/)
- **ARM64.** The tested guest used a locally installed FreeBSD 15.1 UFS disk
  in QCOW2 format. It booted with `edk2-aarch64-code.fd` and a small read-only
  FAT boot volume holding FreeBSD's `loader.efi` as `efi/boot/bootaa64.efi`,
  the matching `boot/kernel/kernel` and the loader configuration. Attach the
  FAT volume and snapshot-protected UFS disk as `virtio-blk-device` devices.
  The loader used `ufs:/dev/gpt/rootfs` and booted single-user. The SCSI
  payload CD was `/dev/cd0`. The public release offers generic `arm64-aarch64`
  install media and the matching boot files in the release sets.
  [FreeBSD images](https://download.freebsd.org/releases/ISO-IMAGES/15.1/)
  · [ARM64 release sets](https://download.freebsd.org/releases/arm64/aarch64/15.1-RELEASE/)

## Linux ARM64 and AMD64

Both libc variants used Alpine 3.22's `vmlinuz-virt` with QEMU's `-kernel`
option and a custom gzip-compressed `newc` initramfs passed with `-initrd`.
Use `console=ttyAMA0 rdinit=/init` on ARM64 and `console=ttyS0 rdinit=/init`
on AMD64. A static BusyBox provides the outer shell. Put the target libc,
loader and startup files in a separate root and run the checks in that
root with `chroot`. The musl root came from the matching Meh Linux musl
toolchain package. For glibc use Debian 12 packages for the chosen
architecture and preserve symlinks when copying the root, including
Debian's top-level `/lib` link where present.
[Alpine ARM64 netboot](https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/aarch64/netboot/)
· [Alpine AMD64 netboot](https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/x86_64/netboot/)
· [Debian glibc packages](https://deb.debian.org/debian/pool/main/g/glibc/)

## OpenBSD 8.0 and macOS

The OpenBSD ARM64 boot check used `miniroot80.img` as a raw virtio block
disk with EDK2 on QEMU `virt`. At the installer prompt, choose **Shell**.
A separate SCSI payload CD was available at `/dev/cd0c`. The release also
publishes `cd80.iso` for AMD64.
[OpenBSD ARM64 media](https://cdn.openbsd.org/pub/OpenBSD/8.0/arm64/)
· [OpenBSD AMD64 media](https://cdn.openbsd.org/pub/OpenBSD/8.0/amd64/)

The macOS checks ran on the host. On Apple silicon, run ARM64 directly
and use `/usr/bin/arch -x86_64` with Rosetta for AMD64.
