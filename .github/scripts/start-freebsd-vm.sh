#!/usr/bin/env bash
# Boot the latest FreeBSD release or CURRENT snapshot with a per-job SSH key on the loopback interface.
set -euo pipefail

job=$RUNNER_TEMP/freebsd-ci
vm=$job/vm
logs=$job/diagnostics
mkdir -p "$vm/seed" "$logs"
cd "$vm"

target=${1:?Specify a FreeBSD major version or current}
download=https://download.freebsd.org
curl_options=(--fail --verbose --show-error --location --retry 3 --connect-timeout 20
    --max-time 900 --proto '=https' --proto-redir '=https')

# Discover the newest published production release or development series.
# Never select beta, RC, or STABLE snapshots for a production job.
if [[ "$target" == current ]]; then
    root=$download/snapshots/VM-IMAGES
    pattern='[0-9]+\.[0-9]+-CURRENT'
elif [[ "$target" =~ ^[1-9][0-9]*$ ]]; then
    root=$download/releases/VM-IMAGES
    pattern="$target"'\.[0-9]+-RELEASE'
else
    echo "Unsupported FreeBSD target: $target" >&2
    exit 1
fi
curl "${curl_options[@]}" "$root/" -o "$logs/image-index.html"
release=$(sed -nE "s|.*href=\"($pattern)/\".*|\\1|p" "$logs/image-index.html" | sort -Vu | tail -n 1)
if [[ ! "$release" =~ ^$pattern$ ]]; then
    if [[ "$target" == current ]]; then
        tee -a "$GITHUB_STEP_SUMMARY" "$logs/snapshot-unavailable.txt" >&2 <<'EOF'
FreeBSD-CURRENT is temporarily unavailable.

No CURRENT snapshot is currently published on the
official FreeBSD download server.

CDE compilation was not attempted.
EOF
        echo '::error title=FreeBSD-CURRENT snapshot unavailable::CDE compilation was not attempted.'
    else
        echo "No published FreeBSD image series found for $target" >&2
    fi
    exit 1
fi
echo "Selected FreeBSD $release"
series=$root/$release/amd64
manifest=$logs/CHECKSUM.SHA256
curl "${curl_options[@]}" "$series/Latest/CHECKSUM.SHA256" -o "$manifest"

if [[ "$target" == current ]]; then
    # The filename includes the snapshot date and revision. Fetch from the
    # dated directory so Latest cannot change between manifest and image.
    release_pattern=${release/./\\.}
    mapfile -t entries < <(sed -nE \
        "s/^SHA256 \\(FreeBSD-$release_pattern-amd64-BASIC-CLOUDINIT-([0-9]{8}-[0-9a-f]+-[0-9]+)-ufs\\.qcow2\\.xz\\) = ([0-9a-f]{64})$/\\1 \\2/p" \
        "$manifest")
    if (( ${#entries[@]} != 1 )); then
        echo 'Expected exactly one CURRENT amd64 UFS cloud image in CHECKSUM.SHA256' >&2
        exit 1
    fi
    read -r snapshot_id checksum <<< "${entries[0]}"
    image=FreeBSD-$release-amd64-BASIC-CLOUDINIT-$snapshot_id-ufs.qcow2
    url=$series/${snapshot_id%%-*}
else
    image=FreeBSD-$release-amd64-BASIC-CLOUDINIT-ufs.qcow2
    url=$series/Latest
    checksum=$(awk -v filename="$image.xz" '$1 == "SHA256" && $2 == "(" filename ")" && $3 == "=" { print $4 }' "$manifest")
fi
if [[ ! "$checksum" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Missing or ambiguous SHA256 for $image.xz" >&2
    exit 1
fi
{
    printf 'FreeBSD release: %s\n' "$release"
    printf 'FreeBSD snapshot: %s\n' "${snapshot_id:-not applicable}"
    printf 'FreeBSD image URL: %s/%s.xz\n' "$url" "$image"
    printf 'FreeBSD image SHA256: %s\n' "$checksum"
} | tee "$logs/image.txt" >> "$GITHUB_STEP_SUMMARY"
printf 'release=%s\n' "$release" >> "$GITHUB_OUTPUT"
if [[ ! -f $image.xz ]]; then
    curl "${curl_options[@]}" "$url/$image.xz" -o "$image.xz"
fi
printf '%s  %s\n' "$checksum" "$image.xz" | sha256sum --check
xz --decompress "$image.xz"
qemu-img resize -q "$image" 20G

ssh-keygen -q -t ed25519 -N '' -C cde-freebsd-ci -f key
printf 'instance-id: cde-freebsd-ci\nlocal-hostname: cde-freebsd\n' > seed/meta-data
# nuageinit reads these files before sshd starts. Keep the guest at the
# release under test instead of rebooting into a first-boot pkgbase update.
cat > seed/user-data <<EOF
#cloud-config
users:
  - name: root
    ssh_authorized_keys:
      - "$(cat key.pub)"
write_files:
  - path: /etc/rc.conf.d/firstboot_pkg_upgrade
    content: 'firstboot_pkg_upgrade_enable="NO"'
  - path: /etc/rc.conf.d/sshd
    content: 'sshd_flags="-o PermitRootLogin=prohibit-password -o PasswordAuthentication=no"'
EOF
xorriso -as mkisofs -quiet -V cidata -J -R -o seed.iso seed

accel=(-accel tcg -cpu max)
if [[ -c /dev/kvm ]]; then
    if [[ ! -w /dev/kvm ]]; then sudo setfacl -m "u:$(id -un):rw" /dev/kvm; fi
    accel=(-accel kvm -cpu host)
fi
qemu-system-x86_64 "${accel[@]}" -smp 2 -m 4096 \
    -drive "file=$image,if=virtio,format=qcow2,discard=unmap" -cdrom seed.iso -boot order=c \
    -nic user,model=virtio-net-pci,ipv6=off,hostfwd=tcp:127.0.0.1:2225-:22 \
    -display none -monitor none -serial "file:$logs/console.log" \
    -daemonize -pidfile "$vm/qemu.pid"

cat > "$job/ssh_config" <<EOF
Host freebsd
    HostName 127.0.0.1
    Port 2225
    User root
    IdentityFile "$vm/key"
    IdentitiesOnly yes
    BatchMode yes
    ConnectTimeout 5
    StrictHostKeyChecking accept-new
    UserKnownHostsFile "$vm/known_hosts"
    ServerAliveInterval 15
    ServerAliveCountMax 4
EOF
deadline=$((SECONDS + 600))
until ssh -F "$job/ssh_config" freebsd true 2>"$logs/ssh.log"; do
    if (( SECONDS >= deadline )) || ! kill -0 "$(<qemu.pid)" 2>/dev/null; then
        cat "$logs/ssh.log" >&2
        tail -80 "$logs/console.log" >&2
        exit 1
    fi
    sleep 5
done
ssh -F "$job/ssh_config" freebsd 'uname -a; df -h /'
