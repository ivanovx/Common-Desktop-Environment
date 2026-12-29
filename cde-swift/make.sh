#!/bin/sh
# Build and install the desktop.
#
#   ./make.sh                      build everything into build/root
#   sudo ./make.sh install         copy it onto the system
#   ./make.sh check                run the tests
#   ./make.sh install --destdir=/tmp/pkg --prefix=/usr/dt --languages=all
#
# Everything is built here, in cde-swift/build. The work is done by
# cdeinstall (Sources/Tools/dtbuild); "./make.sh --help" lists its options.
# Swift 6.0 or newer is needed for the build.
set -e
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/.." && pwd)
tools="$here/build/tools"
# cdeinstall draws the cursors with cairo: on the BSDs a package.
case "$(uname -s)" in
*BSD) flags="-Xcc -I/usr/local/include -Xlinker -L/usr/local/lib -Xlinker -rpath -Xlinker /usr/local/lib" ;;
*) flags= ;;
esac
if command -v swift >/dev/null 2>&1; then
    # shellcheck disable=SC2086
    swift build -c release $flags $CDE_SWIFT_FLAGS --package-path "$here" --scratch-path "$tools" --product cdeinstall
elif [ ! -x "$tools/release/cdeinstall" ]; then
    echo "make.sh: swift is not on PATH; run ./make.sh as a user with Swift first" >&2
    exit 1
fi
[ $# -eq 0 ] && set -- build
exec "$tools/release/cdeinstall" --source="$top" "$@"
