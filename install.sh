#!/bin/sh
# Installs what building and running CDE needs, with the system's package
# manager: apt (Debian, Ubuntu), dnf or yum (Fedora, RHEL and its rebuilds)
# or pkg (FreeBSD). macOS is not supported.
#
# Usage: sudo ./install.sh
# Then:  cd cde && ./make.sh && sudo ./make.sh install

set -e

# Headers and tools for the Swift packages, then what the session runs:
# ksh scripts, xrdb, sessreg, xset/xsetroot, xauth, gencat, tic, rpcbind
# (ToolTalk) and the bitmap fonts.
apt_packages="git pkg-config
    libx11-dev libxt-dev libxext-dev libxpm-dev libsm-dev libice-dev
    libmotif-dev libcairo2-dev librsvg2-dev libpango1.0-dev
    libpam0g-dev libc6-dev libc-dev-bin ncurses-bin
    ksh x11-xserver-utils x11-session-utils xauth rpcbind
    xfonts-100dpi xfonts-75dpi xfonts-base"

dnf_packages="git pkgconf-pkg-config
    libX11-devel libXt-devel libXext-devel libXpm-devel libSM-devel libICE-devel
    motif-devel cairo-devel librsvg2-devel pango-devel
    pam-devel glibc-devel glibc-common ncurses
    ksh xrdb xset xsetroot sessreg xorg-x11-xauth rpcbind
    xorg-x11-fonts-100dpi xorg-x11-fonts-75dpi xorg-x11-fonts-misc"

# PAM, gencat and tic are part of the FreeBSD base system.
pkg_packages="git pkgconf swift
    libX11 libXt libXext libXpm libSM libICE
    open-motif cairo librsvg2 pango
    ksh xrdb xset xsetroot sessreg xauth
    xorg-fonts-100dpi xorg-fonts-75dpi"

need_swift() {
    if ! command -v swift >/dev/null 2>&1; then
        echo ""
        echo "Swift is not installed: run ./swift.sh (swiftly) as your user,"
        echo "and install the system packages swiftly lists."
    fi
}

case "$(uname -s)" in
FreeBSD)
    echo "=== FreeBSD: pkg ==="
    pkg update
    # shellcheck disable=SC2086
    pkg install -y $pkg_packages
    sysrc rpcbind_enable="YES"
    service rpcbind start || true
    ;;
Linux)
    if command -v apt-get >/dev/null 2>&1; then
        echo "=== apt ==="
        apt-get update
        # shellcheck disable=SC2086
        DEBIAN_FRONTEND=noninteractive apt-get install -y $apt_packages
    elif command -v dnf >/dev/null 2>&1; then
        echo "=== dnf ==="
        # shellcheck disable=SC2086
        dnf install -y $dnf_packages
    elif command -v yum >/dev/null 2>&1; then
        echo "=== yum ==="
        # shellcheck disable=SC2086
        yum install -y $dnf_packages
    else
        echo "No apt, dnf or yum found: install the packages by hand." >&2
        exit 1
    fi
    if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now rpcbind || true
    fi
    need_swift
    ;;
*)
    echo "$(uname -s) is not supported: CDE builds on Linux and FreeBSD." >&2
    exit 1
    ;;
esac

echo ""
echo "=== Dependencies installed ==="
echo "Build from the repo:"
echo "  cd cde"
echo "  ./make.sh"
echo "  sudo ./make.sh install"
echo ""
echo "Note: Add hostname to /etc/hosts if CDE fails to start."
