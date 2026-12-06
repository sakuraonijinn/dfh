# Redbox — libvirt/QEMU guest on hub.
# Pairs with modules/disk-image.nix: make-disk-image creates a BIOS/MBR
# /dev/vda with an ext4 root labelled "nixos".
{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";   # label set by make-disk-image — NOT a UUID
    fsType = "ext4";
  };

  boot.loader.grub.device = "/dev/vda";    # MBR of the image disk (BIOS boot)

  boot.initrd.availableKernelModules = [ "virtio_pci" "virtio_blk" "usb_storage" "uas" "xhci_pci" ];
  nixpkgs.hostPlatform = "x86_64-linux";

  swapDevices = [ ];
}
