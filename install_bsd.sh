#!/bin/sh
# FreeBSD dependencies: install.sh now handles FreeBSD, apt and dnf/yum.
exec "$(dirname "$0")/install.sh" "$@"
