#!/bin/sh
# Installs CDE's dependencies with the right script for this system:
#   install_apt.sh      Debian, Ubuntu
#   install_rpm.sh      openSUSE/SUSE, Fedora, AlmaLinux, Rocky, RHEL
#   install_freebsd.sh  FreeBSD
# macOS is not supported.
# Usage: sudo ./install.sh

set -e
here=$(dirname "$0")

case "$(uname -s)" in
FreeBSD) exec sh "$here/install_freebsd.sh" "$@" ;;
Linux)
    if command -v apt-get >/dev/null 2>&1; then
        exec sh "$here/install_apt.sh" "$@"
    elif command -v zypper >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1 ||
         command -v yum >/dev/null 2>&1; then
        exec sh "$here/install_rpm.sh" "$@"
    fi
    echo "No apt, zypper, dnf or yum found: install the packages by hand." >&2
    exit 1
    ;;
*)
    echo "$(uname -s) is not supported: CDE builds on Linux and FreeBSD." >&2
    exit 1
    ;;
esac
