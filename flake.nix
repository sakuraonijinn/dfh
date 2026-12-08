{
  description = "Lab machines: GUI hub + dedicated text-based sdcard-store hosts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    hyprland.url = "github:hyprwm/Hyprland";
  };

  outputs = {  self, nixpkgs, hyprland, ... }:
    let
      system = "x86_64-linux";

      # shared by every host
      commonModules = [
        ./modules/common.nix
        ./modules/sdcard-store.nix
      ];

      mkHost = name: extraModules: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = commonModules ++ extraModules ++ [{
          networking.hostName = name;
        }];
      };
    in
    {
      nixosConfigurations = {
        phone-lab = mkHost "phone-lab" [
          ./modules/hyprland-desktop.nix
          ./modules/bugxhunter.nix
          ./modules/cloudflared.nix
          ./modules/libvirt-host.nix
          ./modules/redbox-tools.nix
          ./hosts/hub/configuration.nix
          ./hosts/hub/hardware-configuration.nix
        ];

        redbox = mkHost "redbox" [
          ./modules/redbox-image.nix
          ./modules/redbox-tools.nix
          ./modules/tailscale.nix
          ./modules/bugxhunter.nix
          ./hosts/redbox/configuration.nix
          ./hosts/redbox/hardware-configuration.nix
        ];

        iosbox = mkHost "iosbox" [
          ./hosts/ios/configuration.nix
          ./hosts/ios/hardware-configuration.nix
        ];

        forensicsbox = mkHost "forensicsbox" [
          ./hosts/forensics/configuration.nix
          ./hosts/forensics/hardware-configuration.nix
        ];
      };
    };
}
