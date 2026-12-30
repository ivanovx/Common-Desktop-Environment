#!/bin/sh
# Dependencies for building and running CDE on Debian and Ubuntu (apt).
# Usage: sudo ./install_apt.sh
# Then:  cd cde-swift && ./make.sh && sudo ./make.sh install

set -e

if ! command -v apt-get >/dev/null 2>&1; then
    echo "apt-get not found: this script is for Debian and Ubuntu." >&2
    exit 1
fi

echo "=== Updating package lists ==="
apt-get update

echo "=== Build tools and headers for the Swift packages ==="
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    git pkg-config \
    libx11-dev libxext-dev libxpm-dev libsm-dev libice-dev \
    libcairo2-dev librsvg2-dev libpango1.0-dev \
    libpam0g-dev libdbus-1-dev libc6-dev ncurses-bin

echo "=== What the session runs ==="
# ksh scripts, xrdb/xset/xsetroot, sessreg, xauth, the D-Bus session bus,
# setxkbmap (keyboard languages of the panel), libXss (screen saver and
# automatic lock), fonts.
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ksh x11-xserver-utils x11-session-utils x11-xkb-utils xauth dbus-daemon libxss1 \
    xfonts-base xfonts-100dpi xfonts-75dpi

if ! command -v swift >/dev/null 2>&1; then
    echo ""
    echo "Swift is not installed: install it with swiftly (https://www.swift.org/install/linux/) as your user."
fi

echo ""
echo "=== Dependencies installed ==="
echo "Build from the repo:"
echo "  cd cde-swift"
echo "  ./make.sh"
echo "  sudo ./make.sh install"
echo ""
echo "Note: Add hostname to /etc/hosts if CDE fails to start."
