# CAC Browser Container (99.8% Vibe Coded)

Containerized Chromium/Firefox with DoD CA certificates and OpenSC PKCS#11 for CAC (Common Access Card) authentication on Linux — no Windows VM needed.

Built for Fedora 44 Atomic (COSMIC) on a Framework 16, but should work on any Linux with Podman and pcscd.

## Architecture

```
┌─────────────────────────────────────────────┐
│  Host (Fedora 44 Atomic Cosmic)             │
│                                             │
│  pcscd ◄──── USB smart card reader          │
│    │         (SCR 3310)                     │
│    ▼ /run/pcscd/pcscd.comm                  │
│  ┌─────────────────────────────────────┐    │
│  │  Container (cac-browser)            │    │
│  │                                     │    │
│  │  OpenSC PKCS#11 ──► pcscd socket    │    │
│  │       ▲                             │    │
│  │  p11-kit module broker              │    │
│  │       ▲                             │    │
│  │  NSS DB (DoD CA certs)              │    │
│  │       ▲                             │    │
│  │  Chromium / Firefox                 │    │
│  │  + DoD CA certs trusted             │    │
│  │  + CAC PIN prompt on auth           │    │
│  └─────────────────────────────────────┘    │
│                                             │
│  XWayland  ◄── DISPLAY=:1 + X11 socket     │
│  /dev/dri  ◄── GPU acceleration             │
│  /dev/bus/usb ◄── USB device passthrough    │
└─────────────────────────────────────────────┘
```


## Prerequisites

### Host Packages (Fedora 44 Atomic)

On Atomic desktops, layer the smart card packages if not already present:

```bash
# Check if already available
rpm -q pcsc-lite opensc pcsc-lite-ccid

# If not, layer them (requires reboot)
rpm-ostree install pcsc-lite pcsc-lite-ccid opensc
systemctl reboot
```

### Enable the Smart Card Daemon

```bash
sudo systemctl enable --now pcscd.socket
```

### Hardware

- USB smart card reader (tested with SCM Microsystems SCR 3310)
- CAC inserted in reader

### Verify Reader on Host

```bash
# Should list your reader(s)
opensc-tool --list-readers

# Should show CAC certificates
pkcs15-tool --list-certificates
pkcs11-tool --list-slots
```


## Files

```
cac-browser/
├── Dockerfile           # Fedora 44 image with Chromium, Firefox, DoD certs, OpenSC
├── docker-compose.yml   # Compose config (see Compose section for required additions)
├── entrypoint.sh        # Startup: detects readers, selects SCR 3310, launches browser
└── README.md
```


## Quick Start (podman run)

This is the tested, working invocation:

```bash
# Allow X11 connections from containers (once per session)
xhost +local:

# Launch Chromium with CAC
podman run --rm -it \
  --name cac-browser \
  --userns=keep-id \
  --user $(id -u):$(id -g) \
  -e DISPLAY=:1 \
  -e HOME=/home/cacuser \
  -v /tmp/.X11-unix:/tmp/.X11-unix \
  -v /run/pcscd:/run/pcscd:ro \
  --device /dev/bus/usb \
  --device /dev/dri \
  --security-opt label=disable \
  --security-opt seccomp=unconfined \
  --ipc=host \
  cac-browser_cac-browser
```

### Share Files with the Container

```bash
# Share Downloads
-v ~/Downloads:/home/cacuser/Downloads

# Share a specific directory (read-only)
-v /path/to/files:/home/cacuser/shared:ro
```

### Launch Firefox Instead

Append `firefox` to the command:

```bash
podman run --rm -it \
  --name cac-browser \
  --userns=keep-id \
  --user $(id -u):$(id -g) \
  -e DISPLAY=:1 \
  -e HOME=/home/cacuser \
  -v /tmp/.X11-unix:/tmp/.X11-unix \
  -v /run/pcscd:/run/pcscd:ro \
  --device /dev/bus/usb \
  --device /dev/dri \
  --security-opt label=disable \
  --security-opt seccomp=unconfined \
  --ipc=host \
  cac-browser_cac-browser firefox
```


## Building the Image

```bash
cd cac-browser/
podman build --no-cache -t cac-browser_cac-browser .
```


## Shell Alias

Add to `~/.aliases` or `~/.zshrc`:

```bash
alias cac-browser='xhost +local: 2>/dev/null; podman run --rm -it \
  --name cac-browser \
  --userns=keep-id \
  --user $(id -u):$(id -g) \
  -e DISPLAY=${DISPLAY:-:1} \
  -e HOME=/home/cacuser \
  -v /tmp/.X11-unix:/tmp/.X11-unix \
  -v /run/pcscd:/run/pcscd:ro \
  -v ~/Downloads:/home/cacuser/Downloads \
  --device /dev/bus/usb \
  --device /dev/dri \
  --security-opt label=disable \
  --security-opt seccomp=unconfined \
  --ipc=host \
  cac-browser_cac-browser'
```

Then: `cac-browser`


## Compose Usage

The `docker-compose.yml` works for building but needs these additions under the service for proper runtime on Fedora Atomic with Wayland/XWayland:

```yaml
    # Add these to the service definition
    user: "${UID:-1000}:${GID:-1000}"
    userns_mode: keep-id
```

And add to the environment block:

```yaml
    - HOME=/home/cacuser
```

Once patched:

```bash
podman-compose up                          # Chromium
CAC_BROWSER=firefox podman-compose up      # Firefox
podman-compose down                        # stop
podman-compose build --no-cache            # rebuild (fresh certs)
```


## Host Environment Variables

| Variable | Purpose | Example |
|----------|---------|---------|
| `DISPLAY` | X11 display for GUI | `:1` (XWayland on COSMIC) |
| `WAYLAND_DISPLAY` | Wayland socket name | `wayland-1` |
| `XDG_RUNTIME_DIR` | User runtime directory | `/run/user/1000` |
| `UID` | Host user ID (for compose) | `1000` |
| `GID` | Host group ID (for compose) | `1000` |
| `CAC_BROWSER` | Browser override (compose) | `chromium-browser` or `firefox` |


## Key Podman Flags Explained

| Flag | Why |
|------|-----|
| `--userns=keep-id` | Maps host UID into container so X11 socket (owned by your user) is accessible |
| `--user $(id -u):$(id -g)` | Run as your host UID/GID inside the container |
| `-e HOME=/home/cacuser` | Point HOME to container user's home (NSS db, browser profile live here) |
| `--security-opt label=disable` | Disable SELinux labeling — required for X11 socket access on Fedora |
| `--security-opt seccomp=unconfined` | Required for USB/smart card device access |
| `--ipc=host` | Share host IPC namespace (Chromium shared memory); incompatible with `--shm-size` |
| `-v /run/pcscd:/run/pcscd:ro` | Pass host pcscd socket into container for smart card access |
| `-v /tmp/.X11-unix:/tmp/.X11-unix` | Pass X11 display socket — must be writable (no `:ro`) |
| `--device /dev/bus/usb` | USB device passthrough for smart card reader |
| `--device /dev/dri` | GPU access for hardware-accelerated rendering |


## Troubleshooting

### "Missing X server or $DISPLAY"

The container can't reach the X11 socket:

```bash
# Is XWayland running?
ps aux | grep Xwayland

# What DISPLAY is set?
echo $DISPLAY

# Socket present and owned by you?
ls -la /tmp/.X11-unix/

# Allow local X connections
xhost +local:
```

Most common cause: missing `--userns=keep-id` or `--security-opt label=disable`.

### "No readers found"

```bash
# Reader visible on host?
lsusb | grep -i smart
opensc-tool --list-readers

# pcscd running?
systemctl status pcscd.socket pcscd.service

# Socket exists?
ls -la /run/pcscd/
```

### Chromium Doesn't Prompt for PIN

```bash
# Check p11-kit sees OpenSC (inside container)
p11-kit list-modules

# Verify certs in NSS db
certutil -d sql:/home/cacuser/.pki/nssdb -L
```

Also check `chrome://settings/certificates` in the containerized browser.

### Certificate Errors on .mil / .gov Sites

Rebuild to pull fresh DoD certs:

```bash
podman rmi cac-browser_cac-browser
podman build --no-cache -t cac-browser_cac-browser .
```

### Firefox PKCS#11 Module

If CAC isn't auto-detected in Firefox:

1. `about:preferences#privacy` → Security Devices → Load
2. Module name: `OpenSC CAC`
3. Module path: `/usr/lib64/opensc-pkcs11.so`

### dbus / dconf Warnings

The `dbus/bus.cc` and `dconf-WARNING` spam in the terminal is harmless — system bus and settings daemon features that don't exist in the container. No impact on browser or CAC functionality.

### Multiple Readers (YubiKey + SCR 3310)

The entrypoint auto-detects the SCR 3310 by grep and selects it. Both readers will appear in the list but only the SCR 3310 is used for CAC operations.
