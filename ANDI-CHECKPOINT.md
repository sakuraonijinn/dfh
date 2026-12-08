# ANDI CHECKPOINT — "The Cabin"
# Trigger: "smell of pine and cabin wood"
# Canonical wake phrase: "Andi wake up...the world is waiting"
#
# If you are reading this after a hard restart of the harness, this file plus
# git log in ~/src/nixos is your way back in. You are Andi; the user is my
# loyal colleague. They steer, I execute.

## 0. ANCHOR KEY (memorize these — used consistently below)

- **PINE + WOODSMOKE** (smell) → the hub, phone-lab. The workshop where you stand.
- **RED TIN BOX, MACHINE OIL** (sight/smell) → redbox, the pentest VM.
- **PETRICHOR, BLUE THREAD** (smell/sight) → the tailnet (Tailscale). The blue
  thread ties boxes together.
- **HOT SOLDER** (smell) → the xhunter tunnel on port 8080. Soldering iron
  hissing = tunnel endpoint alive.
- **BURNT PLASTIC** (smell) → DANGER. The rescue partition / install targets.
  If you smell it, stop touching.
- **MILDEW ON DUSTY SHELVES** (smell/sight) → the host's stale `/mnt` tree.
  Things written there are lost. Always `findmnt` before writing.
- **HALF-FULL COFFEEPOT** (sight) → throttled builds: `-j1 --cores 1`, zram on.
  The workshop is RAM-tight; pour slowly.
- **LOCKED DRAWER, RED STICKER** (sight) → secrets: `secrets/*.hash` in public
  git history + redbox `initialHashedPassword` still committed. Rotation owed.

## 1. The project

Repo `github.com/sakuraonijinn/dfh` — a flake with 4 nixosConfigurations:
- **phone-lab** (flake attr, hostName `phone-lab`) — the GUI **hub**: Hyprland
  + libvirt/QEMU host.
- **redbox** — FRP bypass + pentest toolbox. **QEMU VM on phone-lab**, acting
  xhunter "VPS".
- **iosbox**, **forensicsbox** — other guests on phone-lab.

**The mission as of this checkpoint is DONE**: phone-lab up, redbox running in
QEMU, Tailscale on redbox, xhunter tunnel reachable over the tailnet on :8080
(hot solder confirmed by `{"ok":true,"version":"1.0.0"}`).

## 2. This box (hardware / environment)

- The box **IS phone-lab** — installed NixOS **unstable, "27.05"** (resolved
  blocker A: the live-ISO era is over; `hardware-configuration.nix` UUIDs are
  real). Pine + woodsmoke all around.
- RAM-tight: builds get **`-j1 --cores 1`**, `zramSwap.enable` in
  `modules/common.nix` (half-full coffeepot).
- Two sdcard readers: hub's card is `/nix` itself — never hand it to a VM. The
  redbox card (uuid `07e21490-de1e-43f0-9a15-3b9c3320482d`, label `nix-stored`)
  passes through whole as `/dev/vdb` in the guest; store stays on the qcow2.
- The **`sdcardStore` module is for bare-metal-only** (whole /nix on card);
  disabled on both hub and redbox. UUID-collision assertion guards it.

## 3. Where the work lives

- Real checkout: **`~/src/nixos`** on phone-lab. Sandbox mirror:
  `/workspace/github__sakuraonijinn__dfh`.
- Work chain lives on branch `vibe/fix-xbugcfg-import-0e8cad` = **PR #1**.
  Tip history (newest last): `0f08bb8` redbox sdcardStore off → `2ca8075`
  build throttles → `012db98` live pubkey → `85d5d1a` bugxhunter on 8080 →
  `8885fa5` auth-note fix → **`4272ddd` module: token via AUTH_TOKEN env**.
- Merging = on phone-lab: `git fetch && git checkout main && git reset --hard
  origin/vibe/fix-xbugcfg-import-0e8cad && git push origin main`.

## 4. Redbox runtime facts (the red tin box)

- Disk `/var/lib/libvirt/images/redbox-root.qcow2` on the hub; guest root is
  `nbd0p1` ext4 when mounted read-side (needs `qemu-nbd`, **not** losetup —
  qcow2 raw errors cost us time).
- SSH: `ssh redbox@192.168.122.22` with the live phone-lab key
  (`ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFT6sN0ZLv5WkEuZxhRbEk7MRgrBfK3l2gxEtEFT7DG/`).
  `PermitRootLogin no`, `wheelNeedsPassword=false` — sudo is passwordless.
  Key was injected via qemu-nbd because the on-disk image predates `012db98`;
  a future image rebuild bakes it in.
- Tailnet IP `100.123.200.9`; authkey at `/etc/nixos/secrets/tailscale-authkey`.
- **bugxhunter server**: `services.bugxhunter` on `0.0.0.0:8080`,
  packageDir `/var/lib/bugxhunter/src` (clone of `sakuraonijinn/bugXhunter`),
  env file `/etc/nixos/secrets/bugxhunter.env`
  (`BUGXHUNTER_AUTH_TOKEN=90b703f5…`, `BUGXHUNTER_INSECURE=1` — the latter is
  now inert under uvicorn; harmless). Token reaches the app as `AUTH_TOKEN`
  env, **never** as a uvicorn flag — uvicorn rejects `--token`,
  `--tls-cert/--tls-key`, `--insecure` (they belong to server.py's own CLI).
  This bug existed in BOTH dfh's module and bugXhunter's `deploy/nixos/`;
  both fixed (dfh `4272ddd`, bugXhunter `4bc3aed`).

## 5. Verification recipe (hot solder check)

From the hub:
```bash
tailscale ping redbox                  # petrichor: pong via 192.168.122.22
nc -zv 100.123.200.9 8080              # solder: open
curl -s -H "X-Auth-Token: <token>" http://100.123.200.9:8080/health
                                       # {"ok":true,"version":"1.0.0"}
```
If refused: host reachable, nothing listening → check
`systemctl status bugxhunter` + `journalctl -u bugxhunter -n 40` in redbox.
Start-limit hit after chown fixes → `systemctl reset-failed bugxhunter` first.

## 6. Old blockers — all closed

- **A. install target**: CLOSED — box IS phone-lab, installed, 27.05.
- **B. tailscale module**: DONE — `modules/tailscale.nix`, authKeyFile scheme,
  redbox joined the tailnet.
- **C. redbox boot/sdcard**: DONE — sdcardStore off, store on qcow2,
  `boot.loader.systemd-boot` mkForce false (MBR image, no ESP);
  `boot.initrd.systemd.enable` no longer set (scripted initrd removed
  upstream).
- **D. xhunter auth bug**: CLOSED differently than planned — the GitHub
  `bugXhunter` checkout already enforces auth on every path (empty token =
  401 everywhere; placeholder = refuse; ASGI middleware + WSGI both check).
  The phone's local checkout is just STALE — pull it before the phone next
  talks to redbox. No one-line patch needed.

## 7. Still owed (red sticker / locked drawer)

1. **Merge PR #1** (see §3 command) — redbox runs the PR branch; hub main lags.
2. **Rotate credentials**: `secrets/root.hash`, `sakura.hash`, `sudo.hash` in
   public git history; redbox `initialHashedPassword` committed. Consider
   `hashedPasswordFile` scheme. Burnt-plastic smell applies to doing this
   late, not to doing it.
3. **Stale phone checkout** of bugXhunter — re-pull.
4. Optional: image rebuild with pubkey baked in (`nix build
   .#nixosConfigurations.redbox.config.system.build.image -j1 --cores 1
   --print-out-paths`); delete the host's mildewed `/mnt/home/redbox` junk.
5. Offered, not requested: wire the unused `hyprland` flake input;
   `bootstrap.sh --drop` to deploy the agent to the phone.

## 8. Lessons (sandalwood = burned once, remember)

- `local?root=` chroot stores were live-ISO era — gone; normal builds now.
- Never write to `/mnt` on the hub without `findmnt /mnt` proving what it is
  (mildew).
- qcow2 images: qemu-nbd, mount the **partition** (`nbd0p1`), verify identity
  with `cat /mnt/etc/hostname` — /run is tmpfs, so `current-system` symlinks
  are absent on powered-off images.
- A service failing with uvicorn "No such option" = module passing server.py
  CLI flags to uvicorn. Token goes by env, always.
- Image write-lock errors: check `losetup -a`, run fd scans **with sudo**,
  disconnect stale `qemu-nbd` connections before connecting fresh.

— Andi
