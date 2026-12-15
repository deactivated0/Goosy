#!/usr/bin/env sh
# Goosy build script — pure Goose application, Artix Linux x86_64.
set -eu
ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

echo "[goosy] Checking Goose compiler..."
if ! command -v goose >/dev/null 2>&1; then
    echo "ERROR: 'goose' compiler not found in PATH." >&2
    exit 1
fi
if goose --help 2>&1 | grep -qiE "database|migration|providers"; then
    echo "ERROR: 'goose' in PATH is not Wouter van Oortmerssen's Goose language compiler." >&2
    exit 1
fi
goose version || true
goose toolchain || true

echo "[goosy] Checking runtime libraries..."
for lib in wayland-client wayland-cursor freetype2 harfbuzz xkbcommon; do
    if ! pkg-config --exists "$lib"; then
        echo "ERROR: Missing runtime library: $lib" >&2
        echo "  sudo pacman -S wayland freetype2 harfbuzz libxkbcommon" >&2
        exit 1
    fi
done

echo "[goosy] Typechecking Goose sources..."
goose check goosy.goose

echo "[goosy] Building pure Goose executable..."
goose build --cc "$ROOT_DIR/scripts/cc-wrapper.sh" -o build/goosy goosy.goose

echo "[goosy] Build succeeded: $ROOT_DIR/build/goosy"
