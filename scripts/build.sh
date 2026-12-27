#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_ROOT="$HOME/Library/Application Support/Garmin/ConnectIQ/Sdks"
KEY_FILE="${CONNECTIQ_KEY:-$ROOT_DIR/developer_key.der}"
OUT_DIR="$ROOT_DIR/bin"

find_latest_sdk() {
    if [[ -n "${CONNECTIQ_SDK:-}" && -d "$CONNECTIQ_SDK/bin" ]]; then
        echo "$CONNECTIQ_SDK"
        return 0
    fi
    if [[ ! -d "$SDK_ROOT" ]]; then
        return 1
    fi
    local latest
    latest="$(ls -1d "$SDK_ROOT"/connectiq-sdk-mac-* 2>/dev/null | sort -V | tail -n 1 || true)"
    if [[ -z "$latest" ]]; then
        return 1
    fi
    echo "$latest"
}

SDK_DIR="$(find_latest_sdk || true)"
if [[ -z "$SDK_DIR" ]]; then
    echo "ERROR: No se encontro Garmin Connect IQ SDK en: $SDK_ROOT"
    echo "1. Descarga Connect IQ SDK Manager desde https://developer.garmin.com/connect-iq/sdk/"
    echo "2. Instala el SDK mas reciente y los paquetes de dispositivos (ej. fenix7)."
    exit 1
fi

MONKEYC="$SDK_DIR/bin/monkeyc"
MONKEYDO="$SDK_DIR/bin/monkeydo"

if [[ ! -f "$KEY_FILE" ]]; then
    echo "ERROR: No se encontro la clave de desarrollador: $KEY_FILE"
    echo "Generala con OpenSSL ejecutando:"
    echo "  openssl genrsa -out \"$ROOT_DIR/developer_key.pem\" 4096"
    echo "  openssl pkcs8 -topk8 -inform PEM -outform DER -in \"$ROOT_DIR/developer_key.pem\" -out \"$KEY_FILE\" -nocrypt"
    exit 1
fi

mkdir -p "$OUT_DIR"

MODE="build"
DEVICE="fenix7pro"
if [[ "${1:-}" == "--export" ]]; then
    MODE="export"
elif [[ "${1:-}" == "--sim" ]]; then
    MODE="sim"
    DEVICE="${2:-fenix7pro}"
elif [[ -n "${1:-}" ]]; then
    DEVICE="$1"
fi

JUNGLE="$ROOT_DIR/monkey.jungle"
DEVICE_FLAGS=(-l 2)
case "$MODE:$DEVICE" in
    export:*|*:fr245|*:fenix6|*:fenix6s|*:enduro)
        # These four devices run out of memory in HomeView without source
        # optimization. The SDK still compiles and signs the final program.
        OPT_DIR="$ROOT_DIR/scripts/low-memory"
        if [[ ! -d "$OPT_DIR/node_modules/@markw65/monkeyc-optimizer" ]]; then
            npm ci --prefix "$OPT_DIR" --ignore-scripts --no-audit --no-fund
        fi
        node "$OPT_DIR/generate.mjs" "$SDK_DIR" "$MODE" "$DEVICE"
        JUNGLE="$JUNGLE;$OUT_DIR/low-memory/sources.jungle"
        DEVICE_FLAGS=(-r)
        ;;
esac

if [[ "$MODE" == "export" ]]; then
    IQ_PATH="$OUT_DIR/TrueHRV.iq"
    echo "Exportando paquete multi-dispositivo .iq -> $IQ_PATH"
    "$MONKEYC" \
        -e \
        -o "$IQ_PATH" \
        -f "$JUNGLE" \
        -y "$KEY_FILE" \
        -r \
        -w
    echo "OK: Paquete Connect IQ Store generado en $IQ_PATH"
    echo "Connect IQ Store: https://apps.garmin.com/apps/b790225f-3cf1-43fa-ad95-859e65c1fbe1"
else
    PRG_PATH="$OUT_DIR/TrueHRV-${DEVICE}.prg"
    echo "Compilando para dispositivo '$DEVICE' usando SDK $SDK_DIR ..."
    "$MONKEYC" \
        -d "$DEVICE" \
        -f "$JUNGLE" \
        -o "$PRG_PATH" \
        -y "$KEY_FILE" \
        "${DEVICE_FLAGS[@]}" \
        -w
    echo "OK: Compilado en $PRG_PATH"

    if [[ "$MODE" == "sim" ]]; then
        echo "Lanzando en simulador Connect IQ..."
        open -a "$SDK_DIR/bin/ConnectIQ.app" || true
        sleep 2
        "$MONKEYDO" "$PRG_PATH" "$DEVICE"
    fi
fi
