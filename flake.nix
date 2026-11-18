{
  description = "Lab machines: GUI hub + deicated text-based sdcard-store hosts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
    opencode.url = "github:dan-online/opencode-nix";
    opencode.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, opencode, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      nixosConfigurations = {
        "phone-lab" = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./modules/common.nix
            ./modules/hyprland-desktop.nix
            ./modules/libvirt-host.nix
            ./modules/sdcard-store.nix
            ./modules/redbox-tools.nix
            ./hosts/hub/configuration.nix
            ./hosts/hub/hardware-configuration.nix
          ];
        };

        redbox = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./modules/redbox-tools.nix
            ./hosts/redbox/configuration.nix
            ./hosts/redbox/hardware-configuration.nix
          ];
        };

        iosbox = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./hosts/ios/configuration.nix
            ./hosts/ios/hardware-configuration.nix
          ];
        };

        forensicsbox = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./modules/common.nix
            ./modules/sdcard-store.nix
            ./hosts/forensics/configuration.nix
            ./hosts/forensics/hardware-configuration.nix
          ];
        };
        packages.x86_64-linux.default = [ nixpkgs ];
      };
    };
 }


