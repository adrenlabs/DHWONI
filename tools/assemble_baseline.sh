#!/usr/bin/env bash
# Assembles the Dhwoni working baseline as the UNION of the two archived
# revisions, because neither archive alone is complete:
#
#   REV-03 (logo pipeline)          — missing the SAF import from REV-02
#   REV-02 (SAF import)             — missing the logo pipeline from REV-03
#
# The stored REV-03 ZIP regressed: it was archived from a working tree that had
# lost the REV-02 changes during a workspace reset. Both ZIPs are individually
# intact (checksums verified), so the union is lossless.
#
# Usage: tools/assemble_baseline.sh <rev02.zip> <rev03.zip> <dest>
# Idempotent: wipes and recreates <dest>.
set -euo pipefail

REV02="${1:?path to dhwoni-v1.0.1-saf-import-source.zip}"
REV03="${2:?path to dhwoni-v1.0.0-logo-source.zip}"
DEST="${3:?destination directory}"

echo "[baseline] verifying archive checksums"
EXPECTED_REV02="e8bc223d992f97b4f1ed36c5285bbc4ad4d1a65dbe8c047af7356ea0521761ae"
EXPECTED_REV03="557c089eb9ddedea5ba58ca38a1d6137f11f6b861b1f9938edf8cab18ee7a5a2"
got02=$(sha256sum "$REV02" | cut -d' ' -f1)
got03=$(sha256sum "$REV03" | cut -d' ' -f1)
[ "$got02" = "$EXPECTED_REV02" ] || { echo "[baseline] REV-02 checksum mismatch: $got02"; exit 1; }
[ "$got03" = "$EXPECTED_REV03" ] || { echo "[baseline] REV-03 checksum mismatch: $got03"; exit 1; }
echo "  REV-02 OK $got02"
echo "  REV-03 OK $got03"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "[baseline] extracting"
mkdir -p "$tmp/v02" "$tmp/v03"
unzip -q "$REV02" -d "$tmp/v02"
unzip -q "$REV03" -d "$tmp/v03"

echo "[baseline] REV-03 is the base (newer: logo pipeline, docs)"
rm -rf "$DEST"
mkdir -p "$DEST"
cp -a "$tmp/v03/." "$DEST/"

echo "[baseline] layering REV-02 files that REV-03 lost"
restored=0
while IFS= read -r rel; do
  if [ ! -e "$DEST/$rel" ]; then
    mkdir -p "$DEST/$(dirname "$rel")"
    cp -a "$tmp/v02/$rel" "$DEST/$rel"
    echo "  + $rel"
    restored=$((restored + 1))
  fi
done < <(cd "$tmp/v02" && find . -type f | sed 's|^\./||' | sort)

# MainActivity differs between revisions: REV-02 wires the importer, REV-03 does
# not. Take REV-02's version so SAF import is actually reachable at runtime.
MAIN="app/android/app/src/main/kotlin/com/adrenlabs/dhwoni/MainActivity.kt"
if [ -f "$tmp/v02/$MAIN" ]; then
  cp -a "$tmp/v02/$MAIN" "$DEST/$MAIN"
  echo "  = $MAIN (from REV-02: registers FileImportPlugin)"
fi

echo "[baseline] restored $restored files from REV-02"

# browser_screen.dart differs meaningfully in both directions:
#   REV-02 -> carries the whole SAF import UI (_importFromDevice, MediaPicker)
#   REV-03 -> only relabels the two panels ("ON DISK") and rewrites empty-state copy
# Taking REV-02 wholesale keeps the feature; REV-03's copy is re-applied on top.
BS="app/lib/screens/browser_screen.dart"
cp -a "$tmp/v02/$BS" "$DEST/$BS"
python3 - "$DEST/$BS" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
for old, new in [
    ("'No media yet. Tap IMPORT to pick audio files from '\n"
     "                                'Downloads, Drive or any other document provider.',",
     "'No media yet. Files placed in Documents/media appear below.',"),
    ("'No imported files staged on this device yet.',", "'Documents/media is empty.',"),
    ("header: Text('ON DEVICE', style: DwhTypography.labelMd),",
     "header: Text('ON DISK', style: DwhTypography.labelMd),"),
]:
    if s.count(old) == 1:
        s = s.replace(old, new)
p.write_text(s)
PY
echo "  = $BS (REV-02 SAF logic + REV-03 copy)"

# Surviving docs from the local tree that neither ZIP contains.
for doc in BRAND.md GATE-A-AUDIT.md; do
  if [ ! -e "$DEST/docs/$doc" ] && [ -e "/home/user/repo/docs/$doc" ]; then
    cp -a "/home/user/repo/docs/$doc" "$DEST/docs/$doc"
    echo "  + docs/$doc (from surviving local tree)"
  fi
done

echo "[baseline] files: $(find "$DEST" -type f | wc -l)"
echo "BASELINE_OK"
