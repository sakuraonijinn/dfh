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
  '';

  environment.etc."nixos/shell-functions".text = ''
    # ── BugDeck / bugXhunter ──
    bugdeck() {
      case "$1" in
        build)  (cd ~/src/bugDeck  && bash build.sh) ;;
        apk)    (cd ~/src/bugDeck  && ./gradlew assembleDebug \
                   && echo "[+] app/build/outputs/apk/debug/app-debug.apk") ;;
        lint)   (cd ~/src/bugDeck  && bash verify/check.sh) ;;
        db)     java -cp ~/src/bugDeck/bin FixtureSite ;;
        *)      echo "Usage: bugdeck build|apk|lint|db"; return 1 ;;
      esac
    }

    xbug() {
      case "$1" in
        lint)   (cd ~/src/bugXhunter && python3 -m bugxhunter.selfcheck \
                   && python3 bugxhunter/hooks/lint.py) ;;
        server) (cd ~/src/bugXhunter && python3 -m bugxhunter.server \
                   --host 0.0.0.0 --port 7080) ;;
        cli)    shift; (cd ~/src/bugXhunter && python3 -m bugxhunter.client "$@") ;;
        drop)   shift; xbug-drop "$@" ;;
        *)      echo "Usage: xbug lint|server|cli <cmd>…|drop <cmd>…" ;;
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

    cap() {
      if [ -z "$1" ]; then echo "Usage: cap <target-ip>"; return 1; fi
      sudo bettercap -eval "set arp.spoof.targets $1; arp.spoof on; net.sniff on"
    }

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
    
    MONGODB_URI=mongodb://localhost:27017/_loot                                                                                                           
    PORT=80                                                                                                                                               
    # Example snippet inside your flake's configuration                                                                                                   
    {                                                                                                                                                     
      # … other config …                                                                                                                                  
      environment.etc = with lib; [                                                                                                                       
        # Copy the .env file into /etc (or a sub‑directory you prefer)                                                                                    
        etc."my‑app‑env".source = ./etc/.env;   # path relative to the flake root                                                                         
        # If you want it in a dedicated folder, e.g. /etc/my‑app/                                                                                         

        etc."my‑app".source = ./etc/my‑app/.env;                                                                                                          
      ];
    }                                                                                                                                                                                             
  '';
}
