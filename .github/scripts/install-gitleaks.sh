#!/usr/bin/env bash
# Installs the gitleaks CLI (Linux x64) into a folder, after checking the download against a pinned SHA-256.
# Usage: bash .github/scripts/install-gitleaks.sh <folder>      then add <folder> to PATH.
#
# We use the open-source CLI, not the paid-license GitHub Action.
# To update: pick the new release, download gitleaks_<version>_linux_x64.tar.gz AND the release's
# gitleaks_<version>_checksums.txt, check that they agree (sha256sum), then change BOTH values below.
# Never point this at "latest": the version and the checksum must be reviewed before they are used.
set -euo pipefail

GITLEAKS_VERSION="8.30.1"
GITLEAKS_SHA256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" # gitleaks_8.30.1_linux_x64.tar.gz

dest="${1:?usage: install-gitleaks.sh <folder>}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

url="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
curl --proto '=https' --tlsv1.2 --silent --show-error --fail --location --output "$tmp/gitleaks.tar.gz" "$url"

# Check BEFORE the file is unpacked or run. A wrong checksum stops here.
if ! echo "${GITLEAKS_SHA256}  $tmp/gitleaks.tar.gz" | sha256sum -c - >/dev/null 2>&1; then
  echo "install-gitleaks: checksum mismatch for gitleaks ${GITLEAKS_VERSION}. Not installed." >&2
  exit 1
fi

mkdir -p "$dest"
tar -xzf "$tmp/gitleaks.tar.gz" -C "$dest" gitleaks
echo "installed gitleaks $("$dest/gitleaks" version) (checksum verified)"
