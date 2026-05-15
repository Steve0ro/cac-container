#!/bin/bash
# Reference your CAC reader, just to make sure it runs. In my case its a SCR 3310
set -e

echo "[CAC-Browser] Starting up..."

# PITA..
if [ ! -S /run/pcscd/pcscd.comm ]; then
    echo "[CAC-Browser] No host pcscd socket found, starting local pcscd..."
    if [ "$(id -u)" = "0" ]; then
        /usr/sbin/pcscd --foreground --auto-exit &
        sleep 1
    else
        echo "[CAC-Browser] WARNING: No pcscd socket and not root — smart card may not work."
        echo "[CAC-Browser] Pass the host socket: -v /run/pcscd:/run/pcscd"
    fi
else
    echo "[CAC-Browser] Using host pcscd socket."
fi

echo "[CAC-Browser] Checking for smart card readers..."
if command -v opensc-tool &>/dev/null; then
    READERS=$(opensc-tool --list-readers 2>/dev/null) || true
    echo "$READERS"

    CAC_READER=$(echo "$READERS" | grep -i "SCR 3310" | head -1 | awk '{print $1}')

    if [ -n "$CAC_READER" ]; then
        echo "[CAC-Browser] Using CAC reader #${CAC_READER} (SCR 3310)"
        export OPENSC_READER_NUM="$CAC_READER"
        export OPENSC_OPTS="-r $CAC_READER"
    else
        echo "[CAC-Browser] WARNING: SCR 3310 not found. Available readers listed above."
    fi
fi

BROWSER="${1:-chromium-browser}"
echo "[CAC-Browser] Launching $BROWSER..."

case "$BROWSER" in
    chromium*|chrome*)
        exec chromium-browser \
            --no-sandbox \
            --disable-gpu-sandbox \
            --enable-features=WebAuthentication \
            --use-nss-for-client-auth \
            "$@"
        ;;
    firefox*)
        exec firefox "$@"
        ;;
    *)
        exec "$@"
        ;;
esac
