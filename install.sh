#!/bin/sh
# FreeBSD dependencies for building ivanovx/Common-Desktop-Environment
# Usage: sudo ./install_bsd.sh

set -e

echo "=== Updating package database ==="
pkg update

echo "=== Build tools ==="
pkg install -y \
    autoconf \
    automake \
    libtool \
    pkgconf \
    gmake \
    gcc \
    git \
    bison \
    flex \
    m4 \
    patch \
    ncompress

echo "=== Core CDE + Motif ==="
pkg install -y \
    ksh \
    open-motif \
    opensp \
    tcl86 \
    perl5 \
    libiconv

echo "=== X11 / Motif libraries ==="
pkg install -y \
    libX11 \
    libXt \
    libXext \
    libXmu \
    libXft \
    libXinerama \
    libXpm \
    libXrender \
    libXaw \
    libXScrnSaver \
    libXp \
    libXrandr \
    libXcursor \
    libXfixes \
    libICE \
    libSM \
    xbitmaps

echo "=== Fonts, graphics, utilities ==="
pkg install -y \
    freetype2 \
    fontconfig \
    cairo \
    librsvg2 \
    pango \
    jpeg-turbo \
    bdftopcf \
    mkfontscale \
    font-util \
    xorg-fonts-100dpi \
    xorg-fonts-75dpi \
    xrdb \
    xset \
    xsetroot \
    xauth \
    sessreg

echo "=== RPC / database / other ==="
pkg install -y \
    libtirpc \
    rpcgen \
    lmdb0 \
    ncurses

echo "=== Enabling services ==="
sysrc rpcbind_enable="YES"
sysrc inetd_enable="YES"
service rpcbind start || true
service inetd start || true

echo ""
echo "=== Dependencies installed ==="
echo ""
echo "Build from the repo:"
echo "  cd cde"
echo "  ./autogen.sh"
echo "  ./configure --with-tcl=/usr/local/lib/tcl8.6 MAKE=gmake"
echo "  gmake"
echo "  sudo gmake install"
echo ""
echo "Note: Add hostname to /etc/hosts if CDE fails to start."
