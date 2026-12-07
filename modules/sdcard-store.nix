# Bind-mounts /nix/store onto an external sdcard so the Nix store never
# touches internal storage. Import this on any "text-based, own dedicated
# card" host and set sdcardStore.uuid to that card's filesystem UUID
# (find it with `lsblk -f` or `blkid` after formatting: mkfs.ext4 -L nixstore /dev/sdX1).
{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.sdcardStore;
in
{
  options.sdcardStore = {
    enable = mkOption {
      type = types.bool;
      default = true;
      description = "Bind-mount /nix/store onto an external sdcard.";
    };
    uuid = mkOption {
      type = types.str;
      description = "Filesystem UUID of the sdcard partition (blkid / lsblk -f).";
    };
    deviceTimeoutSeconds = mkOption {
      type = types.int;
      default = 60;
      description = "How long to wait for the card to enumerate before failing boot.";
    };
  };

  config = mkIf cfg.enable {
    # Refuse to build if the store card's UUID is already a fileSystems device
    # (e.g. the same card mounted at /nix) — that double-mounts the card and
    # produces an unbootable system. Point sdcardStore.uuid at this host's
    # dedicated card, or set sdcardStore.enable = false.
    assertions = [ {
      # /mnt/sdcard is the module's own entry and is excluded — only a foreign
      # fileSystems device (e.g. /nix on the same card) is a collision.
      assertion = !(any
        (fs: fs.device == "/dev/disk/by-uuid/${cfg.uuid}"
             && fs.mountPoint != "/mnt/sdcard")
        (attrValues config.fileSystems));
      message = "sdcardStore.uuid ${cfg.uuid} is already mounted via fileSystems — the store card would be double-mounted at boot.";
    } ];

    # Stage-2, not initrd: nix-store.mount (the /nix/store bind) is a stage-2
    # unit, so the initrd copy of this service was ordered against a unit that
    # never exists there and never ran — leaving the bind target missing and
    # dropping boot to emergency.
    systemd.services.setupNixStore = {
      description = "Create Nix store directory on sdcard";
      after = [ "mnt-sdcard.mount" ];
      before = [ "nix-store.mount" "local-fs.target" ];
      wantedBy = [ "local-fs.target" ];
      unitConfig.RequiresMountsFor = "/mnt/sdcard";
      serviceConfig.Type = "oneshot";
      script = ''
        mkdir -p /mnt/sdcard/nix/store
      '';
    };

    fileSystems."/mnt/sdcard" = {
      device = "/dev/disk/by-uuid/${cfg.uuid}";
      fsType = "ext4";
      neededForBoot = true;
      options = [
        "noatime"
        "discard"
        "x-systemd.device-timeout=${toString cfg.deviceTimeoutSeconds}"
        "x-systemd.mount-timeout=${toString cfg.deviceTimeoutSeconds}"
      ];
    };

    fileSystems."/nix/store" = {
      device = "/mnt/sdcard/nix/store";
      fsType = "none";
      options = [
        "bind"
        "noatime"
        "x-systemd.requires-mounts-for=/mnt/sdcard"
      ];
      neededForBoot = true;
    };
  };
}
