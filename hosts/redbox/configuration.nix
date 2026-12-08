# Redbox — FRP bypass + red team pentesting host.
# Replaces the old frpbox (MediaTek-only). Text-based, own dedicated sdcard.
# Runs as a libvirt/QEMU VM on hub.
# Tools: mtkclient, FRP bypass, apktool/jadx/frida, mitmproxy, pentest suite.
{ config, pkgs, lib, ... }:

{
  networking.hostName = "redbox";

  # Headless access: serial console for `virsh console redbox` when the guest
  # has no GUI and network is still being brought up.
  boot.kernelParams = [ "console=ttyS0,115200n8" ];
  systemd.services."serial-getty@ttyS0" = {
    enable = true;
    wantedBy = [ "getty.target" ];
  };

  # Store lives on the qcow2 root image (make-disk-image installs the closure
  # there; on hub that "internal storage" is the 238G card). Binding the
  # (empty) passthrough card over /nix/store shadows the closure and the
  # initrd can't find it — and /nix/store-without-/nix/var is incoherent for
  # nix anyway. The 07e21490 card stays attached as passthrough storage
  # (available at /dev/vdb in the guest for data use); re-enable sdcardStore
  # only for a bare-metal host whose whole /nix lives on its card.
  sdcardStore.enable = false;
  sdcardStore.uuid = "07e21490-de1e-43f0-9a15-3b9c3320482d";

  users.users.root.initialHashedPassword = "$6$15mc.gADrnD3yD4i$FJo5nMOhfEAAfeGFu8nifMswWqqLgf3jaEibNKhUc0U/EShdka6CZdDtL5leWR2jr3eRgRssab1etEYufT./R1";
  boot.initrd.systemd.emergencyAccess = true;
  
  security.sudo.wheelNeedsPassword = false;

  nix.settings.trusted-users = [ "root" "sakura" "redbox" ];

  users.users.redbox = {
    isNormalUser = true;
    extraGroups = [ "wheel" "plugdev" "dialout" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFT6sN0ZLv5WkEuZxhRbEk7MRgrBfK3l2gxEtEFT7DG/ phone-lab"
    ];
  };
  users.groups.plugdev = {};

  services.openssh.enable = true;
  # 8080: xhunter tunnel endpoint reachable over the tailnet.
  networking.firewall.allowedTCPPorts = [ 22 8080 ];

  # Xhunter "VPS": bugXhunter API server, tailnet-reachable at :8080.
  # Runtime inputs provided outside the image:
  #   - /var/lib/bugxhunter/src  = clone of github.com/sakuraonijinn/bugXhunter
  #   - /etc/nixos/secrets/bugxhunter.env = BUGXHUNTER_AUTH_TOKEN=<token>
  # Upstream enforces auth (empty token = 401 everywhere; placeholder token =
  # refuse to start). It also refuses plaintext non-loopback binds, so the
  # env file must set BUGXHUNTER_INSECURE=1 — acceptable because traffic is
  # WireGuard-encrypted on the tailnet.
  services.bugxhunter = {
    enable = true;
    packageDir = "/var/lib/bugxhunter/src";
    host = "0.0.0.0";
    port = 8080;
    environmentFile = "/etc/nixos/secrets/bugxhunter.env";
    openFirewall = true;
  };

  # FRP bypass and device access udev rules
  services.udev.extraRules = ''
    # MediaTek devices (MTK flashing/FRP)
    SUBSYSTEM=="usb", ATTR{idVendor}=="0e8d", MODE="0660", GROUP="plugdev", TAG+="uaccess"
    # USB mass storage (sdcard readers, USB drives)
    SUBSYSTEM=="usb", ATTR{idVendor}=="1d6b", MODE="0660", GROUP="plugdev", TAG+="uaccess"
    # Apple devices (iOS FRP/backup)
    SUBSYSTEM=="usb", ATTR{idVendor}=="05ac", MODE="0660", GROUP="plugdev", TAG+="uaccess"
    # Generic ADB devices
    SUBSYSTEM=="usb", ATTR{idVendor}=="18d1", MODE="0660", GROUP="plugdev", TAG+="uaccess"
    SUBSYSTEM=="usb", ATTR{idVendor}=="04e8", MODE="0660", GROUP="plugdev", TAG+="uaccess"
    SUBSYSTEM=="usb", ATTR{idVendor}=="12d1", MODE="0660", GROUP="plugdev", TAG+="uaccess"
  '';
}
