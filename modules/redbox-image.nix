# Turns any host that imports it into a buildable disk image:
#   nix build .#nixosConfigurations.<host>.config.system.build.image
# Legacy MBR + ext4 labelled "nixos" + grub on /dev/vda — pair with a host
# config whose fileSystems point at /dev/disk/by-label/nixos.
{ pkgs, lib, config, ... }:

{
  system.build.image = import "${pkgs.path}/nixos/lib/make-disk-image.nix" {
    inherit lib config pkgs;
    name = "redbox-image";
    baseName = "redbox";
    format = "qcow2";
    diskSize = 10240;       # MB; guest closure is ~6-8GB
    partitionTableType = "legacy";
    installBootLoader = true;
    copyChannel = false;
  };
}
