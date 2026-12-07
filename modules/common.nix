# Shared across every host. Host-specific files should NOT repeat any of
# this — just import it and layer on top.
{ config, pkgs, lib, ... }:

{
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.timeout = 15;
  boot.kernelParams = [ "rootdelay=3" ];
  boot.initrd.availableKernelModules = [ "usb_storage" "sd_mod" /* keep existing modules */ ];


  time.timeZone = "UTC";
  i18n.defaultLocale = "en_US.UTF-8";

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true;
    min-free = 2 * 1024 * 1024 * 1024;
    max-free = 5 * 1024 * 1024 * 1024;
    # These boxes are RAM-tight — unthrottled parallel builds freeze them
    # before the OOM killer can act. Override per-host with mkForce if a
    # beefier machine ever joins.
    cores = 1;
    max-jobs = 1;
  };
  # Compressed-RAM swap pressure valve for builds and VM bursts.
  zramSwap.enable = true;
  nixpkgs.config = {
    allowUnfree = true;
    problems.handlers = {
      dataset.broken = "warn";
    };
  };

  networking.networkmanager.enable = lib.mkDefault true;
  networking.firewall.enable = true;

  services.openssh = {
    enable = lib.mkDefault false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  
  users.mutableUsers = false;

  environment.systemPackages = with pkgs; [
    git curl wget tree htop ripgrep openssh fd jq unzip gimp python3 ydotool
  ];

  environment.interactiveShellInit = ''
    alias rebuild="sudo nixos-rebuild switch --flake /etc/nixos#$(hostname)"
    alias update="sudo nix flake update --flake /etc/nixos && sudo nixos-rebuild switch --flake /etc/nixos#$(hostname)"
    alias gc="sudo nix-collect-garbage -d && nix-collect-garbage -d"
    alias logs="journalctl -p 3 -xb"
    alias ass="hyprctl hyprpaper wallpaper,/home/sakura/.config/hypr/hyprpaper/wallpaper.png"
  '';

  system.stateVersion = "27.05";
}
