#!/bin/sh
# Dependencies for building and running CDE on RPM systems:
# openSUSE and SUSE (zypper), Fedora, AlmaLinux, Rocky Linux and RHEL (dnf,
# or yum on older releases).
# Usage: sudo ./install_rpm.sh
# Then:  cd cde && ./make.sh && sudo ./make.sh install

set -e

ID=""
ID_LIKE=""
if [ -r /etc/os-release ]; then
    . /etc/os-release
fi
family=" $ID $ID_LIKE "

case "$family" in
*suse*|*sles*)
    echo "=== $ID: zypper ==="
    zypper --non-interactive refresh

    echo "=== Build tools and headers for the Swift packages ==="
    zypper --non-interactive install \
        git pkg-config \
        libX11-devel libXt-devel libXext-devel libXpm-devel libSM-devel libICE-devel \
        motif-devel cairo-devel librsvg-devel pango-devel \
        pam-devel glibc-devel ncurses-utils

    echo "=== What the session runs ==="
    zypper --non-interactive install \
        ksh xrdb xset xsetroot sessreg xauth rpcbind \
        xorg-x11-fonts xorg-x11-fonts-core
    ;;
*fedora*|*rhel*|*centos*)
    if command -v dnf >/dev/null 2>&1; then
        pm=dnf
    elif command -v yum >/dev/null 2>&1; then
        pm=yum
    else
        echo "Neither dnf nor yum found." >&2
        exit 1
    fi
    echo "=== $ID: $pm ==="

    case "$family" in
    *fedora*) ;;
    *)
        # AlmaLinux, Rocky, RHEL: motif-devel and some -devel packages are in
        # CRB (PowerTools on release 8), the rest in EPEL.
        $pm install -y dnf-plugins-core epel-release || true
        $pm config-manager --set-enabled crb 2>/dev/null ||
            $pm config-manager --set-enabled powertools 2>/dev/null || true
        ;;
    esac

    echo "=== Build tools and headers for the Swift packages ==="
    $pm install -y \
        git pkgconf-pkg-config \
        libX11-devel libXt-devel libXext-devel libXpm-devel libSM-devel libICE-devel \
        motif-devel cairo-devel librsvg2-devel pango-devel \
        pam-devel glibc-devel glibc-common ncurses

    echo "=== What the session runs ==="
    $pm install -y ksh xorg-x11-xauth rpcbind \
        xorg-x11-fonts-misc xorg-x11-fonts-75dpi xorg-x11-fonts-100dpi
    # Fedora and release 9 ship the X tools one by one, release 8 in one package.
    $pm install -y xrdb xset xsetroot sessreg ||
        $pm install -y xorg-x11-server-utils
    ;;
*)
    echo "Unknown RPM system '$ID': use zypper (SUSE) or dnf (Fedora, AlmaLinux)." >&2
    exit 1
    ;;
esac

if command -v systemctl >/dev/null 2>&1; then
    systemctl enable --now rpcbind || true
fi

if ! command -v swift >/dev/null 2>&1; then
    echo ""
    echo "Swift is not installed: run ./swift.sh (swiftly) as your user."
fi

echo ""
echo "=== Dependencies installed ==="
echo "Build from the repo:"
echo "  cd cde"
echo "  ./make.sh"
echo "  sudo ./make.sh install"
echo ""
echo "Note: Add hostname to /etc/hosts if CDE fails to start."
