# GUI hub. Internal 30G disk — sdcard-store for /nix/store.
# libvirt/QEMU host for redbox, iosbox, forensicsbox VMs.
# BugDeck + bugXhunter build host
# primary test subject for Scenario X research.
{ config, pkgs, lib, ... }:

{
  networking.hostName = "phone-lab";

  boot.initrd.systemd.emergencyAccess = true;

  # /nix already lives on this card directly (fileSystems."/nix" in
  # hardware-configuration.nix). The sdcard-store bind would stack a second
  # mount of the same fs; the redbox card (07e21490) stays unmounted on the
  # host and is passed through to the guest, which runs its own sdcardStore.
  sdcardStore.enable = false;
  
  nix.settings.trusted-users = [ "root" "sakura" "redbox" ];
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };

  users.users.root = {
    isNormalUser = false;
    hashedPasswordFile = "/etc/nixos/secrets/root.hash";
  };

  users.users.sakura = {
    isNormalUser = true;
    extraGroups = [
      "wheel" "networkmanager" "adbusers" "video" "input" "docker"
      "wireshark" "libvirtd" "uucp"   # uucp: raw serial for uart/mtk dongles
    ];
    shell = pkgs.bash;
    hashedPasswordFile = "/etc/nixos/secrets/sakura.hash";
  };
  
  programs.ydotool.enable = true;
  programs.wireshark.enable = true;
  virtualisation.libvirtd.enable = true;
  virtualisation.docker.enable = true;

  # udev access to MTK bootrom / Samsung heimdall interfaces without root
  services.udev.packages = with pkgs; [
    android-tools          # adb/fastboot rules
    heimdall               # Samsung Download Mode interface
  ];

  environment.systemPackages = with pkgs; [
    # ── BugDeck build/run (Java, no Android SDK needed for core+CLI) ──
    jdk17 gradle android-tools

    # ── bugXhunter build/run (Termux server twin, Go agent, hook lint) ──
    python3 nodejs go

    # ── Android security / APK workflow ──
    apktool jadx apksigner android-tools frida-tools mitmproxy scrcpy
    binwalk         # firmware/partition dump triage (forensicsbox prep)

    # ── Scenario X  toolchain ──
    heimdall        # Samsung Download Mode flasher - ONLY on your own unit

    # ── Core recon ──
    nmap tcpdump bluez bluez-tools

    # Used by `cap` shell fn - must be on system PATH
    bettercap

    (python3.withPackages (p: with p; [
      frida-python androguard pwntools pip requests colorama rich
      scapy impacket pycryptodome paramiko beautifulsoup4 flask
      termcolor       # mtkclient deps if you run it from a git checkout
      capstone
      progressbar2
    ]))

    # ── General utilities not already in common.nix ──
    neovim vim aider-chat file binutils gh

    # ── Genymotion / Android emulator ──
    # Re-add `genymotion` (modules/genymotion.nix) and `virtualbox` here
    # once the base system boots.
  ];

  programs.bash.interactiveShellInit = ''
    [ -f /etc/nixos/shell-functions ] && source /etc/nixos/shell-functions
    # Hub-only VM control helpers; shared library lives in modules/common.nix
    # virsh console: exit with Ctrl+]
    redbox-start() {
      if virsh domstate redbox 2>/dev/null | grep -q running; then
        echo "[!] redbox already running"; return 0
      fi
      echo "[+] Starting Redbox VM..."; virsh start redbox
    }
    redbox-stop() {
      echo "[+] Shutting down Redbox (ACPI)..."
      if virsh shutdown redbox 2>/dev/null; then
        for _ in $(seq 1 15); do
          virsh domstate redbox 2>/dev/null | grep -q "shut off" && { echo "[+] stopped"; return 0; }
          sleep 1
        done
        echo "[!] Graceful shutdown timed out — destroying"; virsh destroy redbox
      else
        virsh destroy redbox 2>/dev/null || echo "[-] Nothing to stop"
      fi
    }
    redbox-console() { virsh console redbox; }
  '';
}
