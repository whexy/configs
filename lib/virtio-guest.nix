# Initrd modules of a QEMU virtio guest, after nixpkgs'
# profiles/qemu-guest.nix. Importing that profile would apply it to every
# host; the platform modules take these behind their own switches.
{
  availableKernelModules = [
    "virtio_net"
    "virtio_pci"
    "virtio_mmio"
    "virtio_blk"
    "virtio_scsi"
    "virtiofs"
    "9p"
    "9pnet_virtio"
    # The virtio_scsi system disk needs it to boot.
    "sd_mod"
  ];
  kernelModules = [
    "virtio_balloon"
    "virtio_console"
    "virtio_rng"
  ];
}
