# Incus virtual machine guest platform.
{ lib, ... }:
{
  options.dotfiles.platform.incusVm.enable = lib.mkEnableOption ''
    the platform of an Incus virtual machine whose hypervisor is not fully
    trusted.

    The guest agent turns off every API that can execute commands or read
    guest files, port forwarding, and interface state (VM IPs in
    `incus list`).

    The system disk is LUKS-encrypted, built into a `<hostName>.qcow2` image
    by `just build-incus-vm <hostName>`, which asks for the passphrase. It
    unlocks at boot with the instance's virtual TPM (an Incus `tpm` device),
    once a key is enrolled in it with
    `systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs= /dev/disk/by-partlabel/disk-main-root`.
    The vTPM's state lives on the hypervisor, so this keeps the disk image
    from being mounted on its own, not from the host's root. The passphrase
    stays a keyslot and is asked for when the TPM cannot unlock
  '';
}
