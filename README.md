# nocloud-usb-vm-recipe

[![build](https://github.com/simplestringdev/nocloud-usb-vm-recipe/actions/workflows/build.yml/badge.svg)](https://github.com/simplestringdev/nocloud-usb-vm-recipe/actions/workflows/build.yml)

A recipe for two things that come up together whenever you want to
provision a cloud VM image on a machine that isn't a cloud: seeding
`cloud-init` with a local ISO instead of a real metadata service, and
passing a real USB device from the host into the guest with QEMU.

## Part 1: NoCloud seeding (verified end-to-end)

Cloud images (Debian's `genericcloud`, Ubuntu's cloud images, etc.) boot
expecting `cloud-init` to find a metadata service and fetch their
configuration from it. On a home-lab hypervisor there is no such
service - `cloud-init`'s **NoCloud** datasource solves that by looking
for a disk volume literally labeled `cidata` containing two files,
`user-data` and `meta-data`. Build that as a local ISO with `mkisofs`
and it works identically to a real cloud's metadata endpoint, fully
offline:

```sh
./scripts/build-seed.sh seed cidata.iso
DISK=debian-genericcloud.qcow2 SEED_ISO=cidata.iso ./scripts/run-vm.sh
```

Tested for real (not just read about) on a home OpenBSD box: built a
seed that sets a hostname, creates a user with an SSH key, and drops a marker
file via `runcmd`; booted a genuine Debian 13 `genericcloud` image
against it under QEMU; SSHed in once cloud-init finished. All three
took effect exactly as written:

```
$ ssh -p 2224 demo@127.0.0.1 'hostname; cat /etc/nocloud-demo-marker; sudo whoami'
nocloud-demo
provisioned by NoCloud seed, no cloud metadata service involved.
cloud-init runcmd executed at Mon Aug 31 00:20:59 UTC 2026
root
```

`seed/user-data` in this repo ships with a placeholder SSH key -
replace it with a real one before using this for anything.

## Part 2: USB passthrough (tested, honest result: didn't work on this host)

QEMU can pass a USB device straight into a guest by vendor:product ID
via `usb-host`, backed by libusb rather than a kernel-specific driver:

```sh
PASSTHROUGH_VENDOR=0x0bda PASSTHROUGH_PRODUCT=0x0129 \
  DISK=debian-genericcloud.qcow2 ./scripts/run-vm.sh
```

This is deliberately not VFIO/PCI passthrough - VFIO needs IOMMU groups
exposed by a Linux kernel and doesn't apply to this host's hypervisor
stack at all, while `usb-host` works the same way on any OS QEMU itself
runs on, because libusb is the thing doing the work.

I tested this for real on the same home OpenBSD box against an actual
attached USB device (a card reader, `0bda:0129`, chosen specifically because nothing
on the host depends on it being available). The result: the guest
booted, the emulated EHCI controller showed up fine, but the real
device never appeared inside the guest at all - no entry under
`/sys/bus/usb/devices`, nothing in `dmesg`. The host side logged
sixteen identical `libusb_kernel_driver_active: -12 [NOT_SUPPORTED]`
warnings, which by itself is expected (OpenBSD's libusb backend simply
doesn't implement that call - Linux-only concept), but the actual
device claim silently never completed either way.

This lines up with an independent finding from a separate project on
the same host: a USB WiFi dongle driver that compiled and loaded
cleanly showed the identical pattern - correct in isolation, but never
reliably reachable through this host's QEMU USB passthrough path. Two
unrelated devices, same host, same failure shape, is enough to call
this a property of the host's QEMU/USB stack rather than a per-device
fluke - and the honest conclusion is: `usb-host` is the right tool for
this job in general, but verify it actually attaches on your specific
host before depending on it, don't assume from the command succeeding
with no error that the device made it through.

## A bug an audit pass found (fixed)

`run-vm.sh` used to `exec qemu-system-x86_64 ...` at the end - which
replaces the shell process outright, so the `trap cleanup EXIT` set up
earlier in the script never actually ran. Every single invocation leaked
its overlay `.qcow2` into `/tmp` instead of being cleaned up - the
comment above the overlay pattern claimed "every run starts from the
same clean base image", which was true for the *base* image but said
nothing about the overlay copies quietly piling up alongside it. Fixed
by dropping the `exec` and letting the script run as a normal foreground
wrapper, so the trap fires once QEMU exits.

## Layout

```
seed/                  NoCloud user-data + meta-data (edit these)
scripts/build-seed.sh  wraps them into a cidata.iso
scripts/run-vm.sh       boots a qcow2 + seed (+ optional USB passthrough)
```

## License

[MIT](LICENSE)
