{ ... }:
{
  imports = [
    /opt/bugXhunter/deploy/nixos/bugxhunter.nix
    /opt/bugXhunter/deploy/nixos/cloudflared.nix
  ];

  services.bugxhunter = {
    enable = true;
    packageDir = /opt/bugXhunter;
    host = "127.0.0.1";
    port = 7080;
    environmentFile = /etc/bugxhunter/env;
    openFirewall = false;
  };

  # Enable after the tunnel exists (step 4).
  services.bugxhunterCloudflared = {
    enable = true;
    tunnelName = "bugxhunter";
    tunnelId = "c1d76995-c6fc-4ef4-adbe-50b55ab8bb63";
    credentialsFile = "/root/.cloudflared/c1d76995-c6fc-4ef4-adbe-50b55ab8bb63.json";
    hostname = "bugxhunter.v3accntc2.info";
    serviceUrl = "http://127.0.0.1:7080";
  };
}
