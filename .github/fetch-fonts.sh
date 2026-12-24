#!/bin/sh
# Download Poppins into <dir>/webroot/fonts. All files or none: on any failure
# the build carries on and the WebUI falls back to Roboto / the system font.
BASE="https://cdn.jsdelivr.net/npm/@fontsource/poppins@5.1.0"
dest="${1:-.}/webroot/fonts"
tmp=$(mktemp -d)

fetch() { curl -fsSL --retry 3 --max-time 30 -o "$tmp/$2" "$BASE/$1"; }
fail() { echo "::warning::Poppins not bundled ($1), using the default font"; rm -rf "$tmp"; exit 0; }

for w in 400 500 600 700; do
  fetch "files/poppins-latin-$w-normal.woff2" "poppins-$w.woff2" || fail "download of weight $w failed"
  [ "$(head -c 4 "$tmp/poppins-$w.woff2")" = "wOF2" ] || fail "weight $w is not a font file"
done
fetch LICENSE OFL.txt || fail "licence download failed"

{ mkdir -p "$dest" && cp "$tmp"/* "$dest"/; } || { rm -rf "$dest"; fail "copy failed"; }
rm -rf "$tmp"
echo "Poppins bundled into $dest"
