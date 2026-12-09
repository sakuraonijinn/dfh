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

  # Shared interactive helper library for every host (bugdeck, xbug, triage,
  # adb/apk/frida helpers, proxy, scan, pentest-shell, cap). Sourced by bash
  # from /etc/nixos/shell-functions. Per-host overrides: XBUG_SRC, BUGDECK_SRC
  # (redbox: export XBUG_SRC=/var/lib/bugxhunter/src).
  environment.etc."nixos/shell-functions".text = ''
    # Source-dir overrides - redbox keeps bugXhunter at /var/lib/bugxhunter/src
    XBUG_SRC="''${XBUG_SRC:-$HOME/src/bugXhunter}"
    BUGDECK_SRC="''${BUGDECK_SRC:-$HOME/src/bugDeck}"
    # (xbug server is owned by services.bugxhunter where it is enabled)
    # ── BugDeck / bugXhunter ──
    bugdeck() {
      case "$1" in
        build)  (cd "$BUGDECK_SRC"  && bash build.sh) ;;
        apk)    (cd "$BUGDECK_SRC"  && ./gradlew assembleDebug \
                   && echo "[+] app/build/outputs/apk/debug/app-debug.apk") ;;
        lint)   (cd "$BUGDECK_SRC"  && bash verify/check.sh) ;;
        db)     java -cp ~/src/bugDeck/bin FixtureSite ;;
        *)      echo "Usage: bugdeck build|apk|lint|db"; return 1 ;;
      esac
    }

    xbug() {
      case "$1" in
        lint)   (cd "$XBUG_SRC" && python3 -m bugxhunter.selfcheck \
                   && python3 bugxhunter/hooks/lint.py) ;;
        server) (cd "$XBUG_SRC" && python3 -m bugxhunter.server \
                   --host 0.0.0.0 --port 7080) ;;
        cli)    shift; (cd "$XBUG_SRC" && python3 -m bugxhunter.client "$@") ;;
        drop)   shift; xbug-drop "$@" ;;
        ai)     shift; xbug-ai "$@" ;;
        *)      echo "Usage: xbug lint|server|cli <cmd>…|drop <cmd>…|ai <serial> [pkg]" ;;
      esac
    }

    # ── Scenario X triage — run this FIRST on any new test subject ──
    triage() {
      if [ -z "$1" ]; then echo "Usage: triage <serial|usb>"; return 1; fi
      echo "== USB debug state =="
      adb shell 'getprop persist.sys.usb.config; getprop service.adb.enable' 2>/dev/null \
        | grep -qx '.*adb.*' && echo "[+] USB debugging was previously enabled" \
        || echo "[-] USB debugging: not enabled (does not rule out toggled-off)"
      echo "== Samsung account (Samsung Apps = remote unlock prayer) =="
      adb shell "dumpsys account | grep -ci samsung.com" 2>/dev/null \
        | grep -qv '^0$' && echo "[+] Samsung account present" \
        || echo "[-] No visible Samsung account (or no adb at all)"
      echo "== Lock screen state (does not need root, via Shizuku-tier dumpsys) =="
      adb shell dumpsys trust 2>/dev/null | head -5 || echo "[-] trust dumpsys blocked"
      echo "== Download Mode / model check (prepare separate heimdall session) =="
      echo "    reboot to download mode manually: heimdall print-pit --no-reboot"
    }

    # ── ADB / APK workflow ──
    adb-pull-apk() {
      if [ -z "$1" ] || [ -z "$2" ]; then
        echo "Usage: adb-pull-apk <device-path> <name>"; return 1
      fi
      adb pull "$1" "$2.apk" && echo "[+] Saved: $2.apk"
    }

    apk-install() {
      if [ -z "$1" ]; then echo "Usage: apk-install <patched.apk> [package]"; return 1; fi
      local pkg="$2"
      [ -n "$pkg" ] && adb uninstall "$pkg" 2>/dev/null
      adb install -r "$1"
    }

    frida-run() {
      if [ -z "$1" ] || [ -z "$2" ]; then echo "Usage: frida-run <package> <script.js>"; return 1; fi
      [ ! -f "$2" ] && echo "[-] Script not found: $2" && return 1
      frida -U -f "$1" -l "$2"
    }

    proxy-on() {
      echo "[+] Starting mitmproxy on 8080..."
      nohup mitmproxy --listen-port 8080 --showhost >/dev/null 2>&1 &
      disown
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x mitmproxy >/dev/null && break; sleep 1
      done
      adb reverse tcp:8080 tcp:8080 2>/dev/null
      adb shell settings put global http_proxy 127.0.0.1:8080
      echo "[+] Proxy active — install mitm CA on device: http://mitm.it"
    }

    proxy-off() {
      adb shell settings put global http_proxy :0
      adb reverse --remove tcp:8080 2>/dev/null
      pkill mitmproxy 2>/dev/null
      echo "[+] Proxy stopped"
    }

    scan() {
      if [ -z "$1" ]; then echo "Usage: scan <target>"; return 1; fi
      mkdir -p ~/scans
      sudo nmap -sV -sC -O -oN ~/scans/$(echo "$1" | tr '/' '_').nmap "$1"
    }

    pentest-shell() {
      echo "[+] Entering ephemeral shell (~4-6GB into sdcard store)..."
      nix shell \
        nixpkgs#metasploit nixpkgs#hashcat nixpkgs#john nixpkgs#hydra \
        nixpkgs#sqlmap nixpkgs#nikto nixpkgs#gobuster nixpkgs#ffuf \
        nixpkgs#whatweb nixpkgs#bettercap nixpkgs#aircrack-ng \
        nixpkgs#recon-ng nixpkgs#theharvester \
        nixpkgs#amass nixpkgs#subfinder nixpkgs#masscan nixpkgs#dnsrecon \
        nixpkgs#dex2jar nixpkgs#enjarify
      echo "[+] Left pentest shell — freeing sdcard store..."
      nix-collect-garbage -d
    }

    # ── xbug-ai — AI-assisted targeting session (aider-chat) ──
    # Usage: xbug-ai <serial|usb> [apk-package]
    # Seeds a per-target workspace with triage intel (INTEL.md) and an
    # optional pulled APK, then opens an interactive aider session scoped to
    # that target. You steer; it reads the intel and proposes next steps.
    # LLM key: put ANTHROPIC_API_KEY=... (or OPENAI_API_KEY=...) in
    # /etc/nixos/secrets/aider.env, chmod 600. Model override: XBUG_AI_MODEL.
    # Refresh intel: XBUG_AI_REFRESH=1 xbug-ai <serial>
    xbug-ai() {
      if [ -z "$1" ]; then echo "Usage: xbug-ai <serial|usb> [apk-package]"; return 1; fi
      local tgt="$1" pkg="$2"
      local dir="$HOME/xbug-ai/$tgt"
      mkdir -p "$dir"
      if [ ! -f "$dir/INTEL.md" ] || [ -n "$XBUG_AI_REFRESH" ]; then
        echo "[+] collecting triage intel -> $dir/INTEL.md"
        triage "$tgt" > "$dir/INTEL.md" 2>&1
      fi
      if [ -n "$pkg" ] && [ ! -f "$dir/$pkg.apk" ]; then
        local path
        path=$(adb shell pm path "$pkg" | head -1 | sed 's/package://;s/\r//')
        [ -n "$path" ] && (cd "$dir" && adb-pull-apk "$path" "$pkg")
      fi
      [ -f /etc/nixos/secrets/aider.env ] \
        && { set -a; . /etc/nixos/secrets/aider.env; set +a; }
      cat > "$dir/CONTEXT.md" <<'XBUGAI'
# Role
You are an interactive pentest advisor in an authorized lab targeting workspace.
INTEL.md holds device triage output; .apk files here are pulled targets.
- Suggest concrete, reversible next steps (frida hooks, mitmproxy flows, APK analysis).
- Only reason from evidence in INTEL.md or files in this workspace; ask when unsure.
- This is a test bench the operator owns; still avoid destructive actions unless asked.
XBUGAI
      local margs=()
      [ -n "$XBUG_AI_MODEL" ] && margs+=( --model "$XBUG_AI_MODEL" )
      (cd "$dir" && exec aider-chat --read CONTEXT.md --read INTEL.md --no-auto-commits "''${margs[@]}")
    }

    cap() {
      if [ -z "$1" ]; then echo "Usage: cap <target-ip>"; return 1; fi
      sudo bettercap -eval "set arp.spoof.targets $1; arp.spoof on; net.sniff on"
    }
  '';

  programs.bash.interactiveShellInit = ''
    [ -f /etc/nixos/shell-functions ] && source /etc/nixos/shell-functions
  '';

  system.stateVersion = "27.05";
}
