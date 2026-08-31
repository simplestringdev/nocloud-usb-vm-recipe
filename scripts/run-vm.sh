#!/bin/sh
# Boots a cloud image under QEMU with the NoCloud seed attached, SSH
# reachable on the host via usermode-net port forwarding, and (if
# PASSTHROUGH_VENDOR/PASSTHROUGH_PRODUCT are set) a single real USB
# device passed through to the guest by vendor:product ID.
#
# Env vars (all optional except DISK):
#   DISK                  path to the cloud image qcow2 (required)
#   SEED_ISO              path to the seed ISO (default: cidata.iso)
#   SSH_PORT              host port forwarded to guest:22 (default: 2222)
#   PASSTHROUGH_VENDOR    e.g. 0x0bda - hex vendor ID of a real USB device
#   PASSTHROUGH_PRODUCT   e.g. 0x0129 - hex product ID of that device
#
# USB passthrough here uses QEMU's libusb-backed usb-host device, not
# VFIO/IOMMU passthrough - that's a deliberate choice, not a limitation
# worked around. VFIO PCI passthrough is Linux-specific (needs IOMMU
# groups exposed by the kernel) and doesn't exist as a concept on this
# host's hypervisor stack at all. usb-host works identically on any OS
# QEMU itself runs on, because it's built on libusb rather than a
# kernel-specific passthrough driver - the tradeoff is it only makes
# sense for USB devices, not arbitrary PCI hardware.
#
# The overlay pattern below (qemu-img create -b) means DISK itself is
# never written to - every run starts from the same clean base image.

set -eu

: "${DISK:?set DISK to the base cloud image qcow2}"
SEED_ISO=${SEED_ISO:-cidata.iso}
SSH_PORT=${SSH_PORT:-2222}
OVERLAY=$(mktemp /tmp/vm-overlay-XXXXXX.qcow2)

cleanup() { rm -f "$OVERLAY"; }
trap cleanup EXIT

# qemu-img is fine writing over the empty file mktemp just created -
# using plain mktemp (not "-u") means the temp name is reserved
# atomically, rather than handed out and then raced by anything else
# on a shared /tmp before qemu-img gets to it.
qemu-img create -f qcow2 -F qcow2 -b "$DISK" "$OVERLAY" >/dev/null

USB_ARGS=""
if [ "${PASSTHROUGH_VENDOR:-}" != "" ] && [ "${PASSTHROUGH_PRODUCT:-}" != "" ]; then
	USB_ARGS="-device usb-ehci,id=usb -device usb-host,vendorid=${PASSTHROUGH_VENDOR},productid=${PASSTHROUGH_PRODUCT},bus=usb.0"
	echo "passing through USB device ${PASSTHROUGH_VENDOR}:${PASSTHROUGH_PRODUCT}" >&2
fi

# Deliberately NOT "exec"-ed: exec would replace this shell process
# with qemu, and the EXIT trap above would then never run, leaking the
# overlay file on every single invocation (found by an audit pass -
# the comment used to claim "every run starts clean", which was true
# for the BASE image but not for /tmp, which just grew one qcow2 per
# run instead). Running it as a normal foreground command means the
# trap fires once qemu exits, cleaning the overlay up for real.
# shellcheck disable=SC2086
qemu-system-x86_64 \
	-m 2048 -smp 2 \
	-drive file="$OVERLAY",if=virtio \
	-drive file="$SEED_ISO",if=virtio,media=cdrom \
	-netdev user,id=net0,hostfwd=tcp::"$SSH_PORT"-:22 \
	-device virtio-net-pci,netdev=net0 \
	$USB_ARGS \
	-nographic
