#!/usr/bin/env bash
# Point the Fumes cask at a release: download its Fumes.zip, hash it, and
# rewrite the `version` and `sha256` lines in place.
#
# If the GitHub CLI is installed, the zip's build provenance attestation is
# verified first (set FUMES_SKIP_VERIFY=1 to skip that).
#
# Usage: update-cask.sh <version> <path/to/fumes.rb>
#   e.g. update-cask.sh 0.2.0 ../homebrew-tap/Casks/fumes.rb
#        update-cask.sh v0.2.0 Casks/fumes.rb      (leading "v" is fine)
set -euo pipefail

usage() { echo "usage: $0 <version> <path/to/fumes.rb>" >&2; }

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi
if [[ $# -ne 2 ]]; then
  usage
  exit 64
fi

version="${1#v}"
cask="$2"
repo="${FUMES_REPO:-harshpreet931/fumes}"

if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+)*([-.][0-9A-Za-z.]+)?$ ]]; then
  echo "error: '$1' does not look like a version" >&2
  exit 65
fi
if [[ ! -f "$cask" ]]; then
  echo "error: cask file not found: $cask" >&2
  exit 66
fi

url="https://github.com/${repo}/releases/download/v${version}/Fumes.zip"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Downloading $url"
curl --fail --location --silent --show-error --retry 3 --output "$tmp/Fumes.zip" "$url"

if [[ "${FUMES_SKIP_VERIFY:-0}" != "1" ]]; then
  if command -v gh >/dev/null 2>&1; then
    echo "Verifying build provenance"
    gh attestation verify "$tmp/Fumes.zip" -R "$repo" >/dev/null
  else
    echo "warning: gh not found, skipping attestation check" >&2
  fi
fi

sha="$(shasum -a 256 "$tmp/Fumes.zip" | cut -d' ' -f1)"

# Rewrite only the top-level stanzas (two-space indent), keeping the file's
# other lines untouched. Write to a temp file, then move it into place.
sed -E \
  -e "s/^  version \"[^\"]*\"/  version \"${version}\"/" \
  -e "s/^  sha256 (\"[0-9a-f]*\"|:no_check)/  sha256 \"${sha}\"/" \
  "$cask" > "$tmp/fumes.rb"

grep -q "^  version \"${version}\"" "$tmp/fumes.rb" || { echo "error: no version line in $cask" >&2; exit 1; }
grep -q "^  sha256 \"${sha}\"" "$tmp/fumes.rb" || { echo "error: no sha256 line in $cask" >&2; exit 1; }

cat "$tmp/fumes.rb" > "$cask"
echo "Updated $cask -> version $version, sha256 $sha"
