#!/usr/bin/env bash
#
# Bump rift-bin to the latest release in the upstream apt repository.
#
# Trust chain: pinned key (rift-archive-key.asc, fingerprint below)
#   -> InRelease signature -> Packages sha256 -> .deb sha256.
# Only the signed text of InRelease is used, never the raw file.
#
# The EULA is not signed: when it changes, its new checksum is written
# and you are told to review it.

set -euo pipefail

base=https://riftforeve.online/download
fpr=3622B0D54FCF5E026AD95C57E1B713CDA8CD3B2A

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

cd "$(dirname "$0")"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GNUPGHOME="$tmp/gnupg"
install -dm700 "$GNUPGHOME"

gpg -q --import rift-archive-key.asc
gpg --with-colons --fingerprint | grep -qx "fpr:::::::::${fpr}:" \
  || die "rift-archive-key.asc is not key $fpr"

curl -fsSL -o "$tmp/InRelease" "$base/debian/InRelease"
curl -fsSL -o "$tmp/Packages" "$base/debian/Packages"

gpg -q --status-fd 3 --output "$tmp/Release" --decrypt "$tmp/InRelease" \
  3>"$tmp/status" 2>/dev/null || die 'InRelease signature does not verify'
grep -q "^\[GNUPG:\] VALIDSIG $fpr " "$tmp/status" \
  || die "InRelease is not signed by $fpr"

want=$(awk '/^SHA256:/ { s = 1; next } /^[^ ]/ { s = 0 } s && $3 == "Packages" { print $1 }' "$tmp/Release")
got=$(sha256sum "$tmp/Packages" | cut -d' ' -f1)
[[ -n $want && $want == "$got" ]] || die 'Packages does not match the signed Release'

field() { sed -n "s/^$1: //p" "$tmp/Packages"; }
[[ $(field Package) == rift && $(field Architecture) == amd64 ]] \
  || die 'unexpected Packages contents'
ver=$(field Version)
debsum=$(field SHA256)
[[ $ver =~ ^[0-9]+(\.[0-9]+)*$ && $debsum =~ ^[0-9a-f]{64}$ ]] \
  || die "unexpected version '$ver' or checksum '$debsum'"

curl -fsSL -o "$tmp/eula.txt" https://riftforeve.online/eula.txt
eulasum=$(sha256sum "$tmp/eula.txt" | cut -d' ' -f1)

read -r oldver olddeb oldeula < <(
  bash -c 'source ./PKGBUILD && echo "$pkgver ${sha256sums[0]} ${sha256sums[1]}"'
)

if [[ $ver == "$oldver" && $debsum == "$olddeb" && $eulasum == "$oldeula" ]]; then
  echo "rift-bin is up to date ($ver)"
  exit 0
fi

sed -i \
  -e "s/^pkgver=.*/pkgver=$ver/" \
  -e "s/^pkgrel=.*/pkgrel=1/" \
  -e "s/$olddeb/$debsum/" \
  -e "s/$oldeula/$eulasum/" \
  PKGBUILD

echo "rift-bin: $oldver -> $ver"
if [[ $eulasum != "$oldeula" ]]; then
  echo 'note: the EULA changed, review it before building:'
  echo "  curl -fsSL https://riftforeve.online/eula.txt | less"
fi
