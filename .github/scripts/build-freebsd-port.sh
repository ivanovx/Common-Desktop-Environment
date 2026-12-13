#!/bin/sh
# Run in a fresh FreeBSD guest. The ports framework owns every build phase.
set -eu
export BATCH=yes ASSUME_ALWAYS_YES=yes
job=/var/tmp/cde-ci
logs=$job/diagnostics
mkdir -p "$logs" "$job/packages"

test "$(uname -sm)" = 'FreeBSD amd64'
target=${2:?Expected the resolved FreeBSD release}
case "$(freebsd-version -u)" in
    "$target"|"$target"-p[0-9]*) ;;
    *) echo "Expected a FreeBSD $target userland" >&2; exit 1 ;;
esac
freebsd-version -kru > "$logs/freebsd-version.txt"
cd "$job"
test "$(sha256 -q cde-source.tar.gz)" = "$(cat source.sha256)"

# Ports main uses the latest package repository for its dependencies.
# FreeBSD 14 uses the legacy FreeBSD repository name; disable it to avoid
# mixing quarterly and latest packages. Define the SRV and signature settings
# explicitly rather than relying on defaults from a newer FreeBSD release.
mkdir -p /usr/local/etc/pkg/repos
cat > /usr/local/etc/pkg/repos/FreeBSD.conf <<'EOF'
FreeBSD: { enabled: false }
FreeBSD-ports: {
    url: "pkg+https://pkg.FreeBSD.org/${ABI}/latest",
    enabled: true,
    mirror_type: "srv",
    signature_type: "fingerprints",
    fingerprints: "/usr/share/keys/pkg"
}
EOF
pkg install -y -r FreeBSD-ports git-lite python3
archive_commit=$(gzip -dc cde-source.tar.gz | git get-tar-commit-id)
test "$archive_commit" = "$1"

git clone --quiet --depth 1 --single-branch --branch main \
    https://git.FreeBSD.org/ports.git /usr/ports
cd /usr/ports/x11/cde-devel
{
    printf 'FreeBSD ports commit: %s\n' "$(git rev-parse HEAD)"
    for var in PKGORIGIN PKGNAME GH_TAGNAME WRKSRC_SUBDIR CONFIGURE_ARGS MAKE_JOBS_UNSAFE; do
        printf '%s: ' "$var"
        make -V "$var"
    done
} | tee "$logs/port.txt"
cp Makefile distinfo "$logs/"
make install-missing-packages
pkg query '%n-%v' | sort > "$logs/dependencies.txt"

python3 "$job/report-freebsd-motif.py" --phase build --output-dir "$logs"

make extract

work=$(realpath "$(make -V WRKDIR)")
wrksrc=$(realpath "$(make -V WRKSRC)")
root=$(dirname "$wrksrc")
# Keep the framework's extraction cookie in WRKDIR. Replace the whole Git
# archive, including files outside cde/ and files deleted since the stock pin.
test "$wrksrc" = "$root/cde"
test "$(dirname "$root")" = "$work"
test -f "$wrksrc/configure.ac"
fresh=$(mktemp -d "$work/cde-event.XXXXXX")
tar -xof "$job/cde-source.tar.gz" -C "$fresh"
test -f "$fresh/cde/configure.ac"
rm -rf -- "$root"
mv "$fresh" "$root"
printf 'CDE commit supplied to make patch: %s\n' "$archive_commit" | tee -a "$logs/port.txt"

save_failure_logs() {
    if [ "$?" -ne 0 ]; then
        (cd "$wrksrc" && find . -type f \( -name '*.rej' -o -name config.log \) -print0 |
            tar -czf "$logs/port-failure.tar.gz" --null -T -) || :
    fi
}
trap save_failure_logs EXIT

package=$(make -V WRKDIR_PKGFILE)
test ! -e "$package"
make patch
make stage
make check-plist
make stage-qa
make package
test -s "$package"

# Install the newly built archive and exercise the installed desktop shell.
pkg add "$package"
test "$(pkg query '%o' cde-devel)" = x11/cde-devel
pkg check -ds cde-devel
dt=$(make -V DT_PREFIX)
test -x "$dt/bin/dtterm"
test -x "$dt/bin/dtwm"
python3 "$job/report-freebsd-motif.py" --phase install --output-dir "$logs"
"$dt/bin/dtksh" -c 'print "FreeBSD CDE package smoke test passed"'
pkg info -l cde-devel > "$logs/package-contents.txt"
sha256 "$package" | tee "$logs/package.sha256"
cp -p "$package" "$job/packages/"
