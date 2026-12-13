#!/bin/sh
# Read Motif provenance inside the OpenBSD guest, from the x11/cde port directory.
set -eu

phase=$1
logs=$2
dtwm=${3-}
origin=x11/motif
localbase=$(make show=LOCALBASE)
x11base=$(make show=X11BASE)
header="$localbase/include/Xm/Xm.h"

package=$(pkg_info -e "$origin")
version=${package#motif-}
version=${version%%-*}
epoch=$(printf '%s\n' "$version" | sed -nE 's/.*v([0-9]+)$/\1/p')
release=$(printf '%s\n' "$version" | sed -nE 's/.*p([0-9]+)(v[0-9]+)?$/\1/p')
files=$(pkg_info -qL "$package")
test -f "$header"
printf '%s\n' "$files" | grep -Fxq "$header"

linkage=
case "$phase" in
    build)
        label=Build
        library=$(printf '%s\n' "$files" |
            awk -v dir="$localbase/lib/" 'index($0, dir "libXm.so.") == 1 { print; exit }')
        ;;
    install)
        label=Installed
        ldd "$dtwm" > "$logs/dtwm-ldd.txt"
        linkage=$(awk '$NF ~ /\/libXm[.]so([.][0-9]+)+$/ { print; exit }' "$logs/dtwm-ldd.txt")
        library=$(printf '%s\n' "$linkage" | awk '{print $NF}')
        ;;
    *) printf 'Unknown Motif report phase: %s\n' "$phase" >&2; exit 1 ;;
esac
if test -z "$library" || ! test -f "$library" ||
    ! printf '%s\n' "$files" | grep -Fxq "$library"; then
    printf 'No %s libXm owned by %s: %s\n' "$phase" "$package" "$library" >&2
    exit 1
fi

macros=$(cc -dM -E -x c -I"$localbase/include" -I"$x11base/include" \
    -include "$header" /dev/null)
declarations=$(printf '%s\n' "$macros" |
    awk '$2 ~ /^Xm(VERSION|REVISION|UPDATE_LEVEL|VERSION_STRING)$/')
motif_version=$(printf '%s\n' "$declarations" | awk '
    $2 == "XmVERSION" { major = $3 }
    $2 == "XmREVISION" { minor = $3 }
    $2 == "XmUPDATE_LEVEL" { update = $3 }
    END {
        if (major == "" || minor == "" || update == "") exit 1
        print major "." minor "." update
    }')

identity=$(printf '%s\n' "$package" "$motif_version" "$library")
if test "$phase" = build; then
    printf '%s\n' "$identity" > "$logs/motif-build.identity"
else
    build_identity=$(cat "$logs/motif-build.identity")
    build_package=$(printf '%s\n' "$build_identity" | sed -n '1p')
    matches=no
    if test "$identity" = "$build_identity"; then
        matches=yes
    fi
fi

# Use the same headings and common field order as Arch and FreeBSD package CI.
rows=$(
    printf '%s\t%s\n' \
        'Motif package' motif \
        'Package version' "$version" \
        'Epoch' "${epoch:-0}" \
        'Motif version' "$motif_version" \
        'Package release' "${release:-0}" \
        'Library' "$library" \
        'Port origin' "$origin" \
        'Header package' "motif $version"
    if test "$phase" = install; then
        printf '%s\t%s\n' 'Build package' "motif ${build_package#motif-}" 'Matches build' "$matches"
    fi
)

metadata=$(pkg_info -f "$package" | awk '/^@cwd / { exit } {print}')
details=$(
    printf '%s\n\nXm.h version:\n%s\n' "$metadata" "$declarations"
    if test -n "$linkage"; then
        printf '\ndtwm libXm:\n%s\n' "$linkage"
    fi
)
stem="$logs/motif-$phase"
{
    printf 'Motif: %s\n\n' "$label"
    printf '%s\n' "$rows" | awk -F '\t' '{printf "%s: %s\n", $1, $2}'
    printf '\n%s\n' "$details"
} > "$stem.txt"
{
    printf '### Motif: %s\n\n| Field | Value |\n|---|---|\n' "$label"
    printf '%s\n' "$rows" | awk -F '\t' '{printf "| %s | %s |\n", $1, $2}'
    printf '\n<details>\n<summary>Package details</summary>\n\n~~~text\n%s\n~~~\n\n</details>\n' "$details"
} > "$stem.md"
