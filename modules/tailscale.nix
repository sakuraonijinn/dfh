# Tailscale for redbox — the acting xhunter "VPS".
# Reachability over the tailnet replaces the need for GatewayPorts.
# No advertise-routes / exit-node baked in.
# Requires the pre-auth key on the guest, out of store/git:
#   sudo mkdir -p /etc/nixos/secrets
#   echo 'tskey-auth-...' | sudo tee /etc/nixos/secrets/tailscale-authkey
#   sudo chmod 600 /etc/nixos/secrets/tailscale-authkey
{ ... }:

{
  services.tailscale = {
    enable = true;
    authKeyFile = "/etc/nixos/secrets/tailscale-authkey";
    openFirewall = false;
  };
}
