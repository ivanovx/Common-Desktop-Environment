#!/bin/sh
# Dependencies for building and running CDE on FreeBSD (pkg).
# PAM (OpenPAM), gencat and tic are part of the base system.
# Usage: sudo ./install_freebsd.sh
# Then:  cd cde && ./make.sh && sudo ./make.sh install

set -e

if [ "$(uname -s)" != "FreeBSD" ]; then
    echo "This script is for FreeBSD." >&2
    exit 1
fi

echo "=== Updating package database ==="
pkg update

echo "=== Swift, build tools and libraries ==="
pkg install -y \
    git pkgconf swift \
    libX11 libXt libXext libXpm libSM libICE \
    open-motif cairo librsvg2 pango

echo "=== What the session runs ==="
pkg install -y \
    ksh xrdb xset xsetroot sessreg xauth \
    xorg-fonts-100dpi xorg-fonts-75dpi

echo "=== Enabling rpcbind (ToolTalk) ==="
sysrc rpcbind_enable="YES"
service rpcbind start || true

echo ""
echo "=== Dependencies installed ==="
echo "Build from the repo:"
echo "  cd cde"
echo "  ./make.sh"
echo "  sudo ./make.sh install"
echo ""
echo "Note: Add hostname to /etc/hosts if CDE fails to start."
