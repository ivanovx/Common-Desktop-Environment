#!/bin/sh
# Build and install the desktop.
#
#   ./make.sh                      build everything into build/root
#   sudo ./make.sh install         copy it onto the system
#   ./make.sh check                run the tests
#   ./make.sh install --destdir=/tmp/pkg --prefix=/usr/dt
#
# Everything is built here, in emma/build. The work is done by
# edsinstall (Sources/Tools/dtbuild); "./make.sh --help" lists its options.
# Swift 6.0 or newer is needed for the build.
set -e
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/.." && pwd)
tools="$here/build/tools"
# edsinstall draws the cursors with cairo: on FreeBSD a package.
case "$(uname -s)" in
FreeBSD) flags="-Xcc -I/usr/local/include -Xlinker -L/usr/local/lib -Xlinker -rpath -Xlinker /usr/local/lib" ;;
*) flags= ;;
esac
if command -v swift >/dev/null 2>&1; then
    # shellcheck disable=SC2086
    swift build -c release $flags $EDS_SWIFT_FLAGS --package-path "$here" --scratch-path "$tools" --product edsinstall
elif [ ! -x "$tools/release/edsinstall" ]; then
    echo "make.sh: swift is not on PATH; run ./make.sh as a user with Swift first" >&2
    exit 1
fi
[ $# -eq 0 ] && set -- build
exec "$tools/release/edsinstall" --source="$top" "$@"
