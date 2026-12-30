#!/usr/bin/env bash
# Run from the repository root after the browser checks have passed.
set -euo pipefail
binary=$1
version=$2
[[ $version =~ ^([0-9]+\.[0-9]+\.[0-9]+)-B\.([0-9]+)\.g([0-9a-f]{10})\.L$ ]] || exit 1
# Sort beta builds before the final version and order successive pushes numerically.
deb_version="${BASH_REMATCH[1]}~B.${BASH_REMATCH[2]}.g${BASH_REMATCH[3]}.L"
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
chmod 755 "$root"
install -Dm755 "$binary" "$root/usr/bin/opencode-leander"
install -Dm644 LICENSE "$root/usr/share/doc/opencode-leander/copyright"
install -d -m755 "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<EOF
Package: opencode-leander
Version: $deb_version
Architecture: amd64
Maintainer: Leander-Andersen <116058453+Leander-Andersen@users.noreply.github.com>
Homepage: https://github.com/Leander-Andersen/opencode
Depends: libc6, ca-certificates
Description: OpenCode Leander beta CLI and embedded web server
 Run opencode-leander to use the system package alongside a user installation.
EOF
mkdir -p debian
file="opencode-leander_${deb_version}_amd64.deb"
dpkg-deb --root-owner-group -Zgzip -z3 --build "$root" "debian/$file"
(cd debian && sha256sum "$file" > SHA256SUMS)
