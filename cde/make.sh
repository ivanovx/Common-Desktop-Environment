#!/bin/sh
# Build and install the desktop.
#
#   ./make.sh                      build everything into ../build/root
#   sudo ./make.sh install         copy it onto the system
#   ./make.sh check                run the tests
#   ./make.sh install --destdir=/tmp/pkg --prefix=/usr/dt --languages=all
#
# The work is done by cdeinstall (cde-swift, Sources/Tools/dtbuild); "./make.sh --help"
# lists its options. Swift 6.0 or newer is needed for the build.
set -e
top=$(cd "$(dirname "$0")/.." && pwd)
tools="$top/build/tools"
if command -v swift >/dev/null 2>&1; then
    swift build -c release --package-path "$top/cde-swift" --scratch-path "$tools" --product cdeinstall
elif [ ! -x "$tools/release/cdeinstall" ]; then
    echo "make.sh: swift is not on PATH; run ./make.sh as a user with Swift first" >&2
    exit 1
fi
[ $# -eq 0 ] && set -- build
exec "$tools/release/cdeinstall" --source="$top" "$@"
