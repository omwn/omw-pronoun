#!/usr/bin/env bash
#
# cygnet.sh - Build the Cygnet site for omw-pronoun: the web UI, the static
#             data it reads, and the databases
#
# Usage: bash cygnet.sh [--rebuild]
#   --rebuild   Wipe the Cygnet work directory first
#
# Run build.py first: this stages its release/omw-pronoun-VERSION/ lexicons.
# Needs a clone of omwn/cygnet next to this repository.
#
# Produces:
#   docs/index.html, relations.json, local.json
#                                  the web UI (committed)
#   docs/data/, docs/summaries/    the static data the page reads, so that it
#                                  downloads no database (gitignored)
#   docs/lmf/                      the cleaned WN-LMF file of each lexicon, which
#                                  its page offers for download (gitignored)
#   release/pronoun-site-data.tar.gz
#                                  those three directories, which the Pages
#                                  workflow unpacks into docs/
#   release/pronoun-cygnet.db.gz, release/pronoun-provenance.db.gz
#                                  the databases, for download only
# Attach the three release/pronoun-* files to the GitHub release.

set -euo pipefail

VERSION="0.2.1"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
CYGNET_DIR="$(cd "$PROJECT_DIR/../cygnet" && pwd)"
CYGNET_WORK="$PROJECT_DIR/build/cygnet-work"
RELEASE="$PROJECT_DIR/release/omw-pronoun-$VERSION"
RAW_WNS="$CYGNET_WORK/bin/raw_wns"
SITE_ARCHIVE="$PROJECT_DIR/release/pronoun-site-data.tar.gz"

if [[ "${1:-}" == "--rebuild" ]]; then
    echo "Cleaning the Cygnet work directory"
    rm -rf "$CYGNET_WORK"
fi

if [[ ! -d "$RELEASE" ]]; then
    echo "No $RELEASE: run 'uv run build.py' first" >&2
    exit 1
fi

mkdir -p "$RAW_WNS"
cp "$PROJECT_DIR/etc/wordnets.toml" "$CYGNET_WORK/wordnets.toml"

# Download first, then put the locally built collection in place of the
# published one.  Staging it before the download does not work: the download
# step fetches the collection's URL whatever is there, and deletes the other
# files of its name.
bash "$CYGNET_DIR/build.sh" --work-dir "$CYGNET_WORK" --download-only
find "$RAW_WNS" -maxdepth 1 -name 'omw-pronoun*.xml' -delete
find "$RELEASE" -name 'omw-pronoun*.xml' -exec cp {} "$RAW_WNS/" \;
# The collection's README, LICENSE and citation, if it has them, which Cygnet
# packages with each cleaned lexicon.
rm -rf "$RAW_WNS/extras/omw-pronoun"
mkdir -p "$RAW_WNS/extras/omw-pronoun"
find "$RELEASE" -maxdepth 1 -type f -exec cp {} "$RAW_WNS/extras/omw-pronoun/" \;

# --all-languages: keep every language, not only those with another wordnet.
bash "$CYGNET_DIR/build.sh" --work-dir "$CYGNET_WORK" --build-only --all-languages

echo "Packing the static data and the lexicon downloads"
FILE_LIST="$(mktemp)"
trap 'rm -f "$FILE_LIST"' EXIT
# The data files are those the build's manifest names, so a pack left in the
# work directory by an earlier build is not shipped.
python3 "$CYGNET_DIR/scripts/data_files.py" "$CYGNET_WORK/web/data" > "$FILE_LIST"
echo "summaries" >> "$FILE_LIST"
# The cleaned WN-LMF archives, which each lexicon's page links as lmf/NAME.
echo "lmf" >> "$FILE_LIST"
# Owner 0: the archive is published, and need not name who built it.
tar -czf "$SITE_ARCHIVE" --owner=0 --group=0 --numeric-owner \
    -C "$CYGNET_WORK/web" -T "$FILE_LIST"

echo "Deploying to docs/"
cp "$CYGNET_DIR/web/index.html"        "$PROJECT_DIR/docs/"
cp "$CYGNET_DIR/web/relations.json"    "$PROJECT_DIR/docs/"
cp "$PROJECT_DIR/etc/local.json"       "$PROJECT_DIR/docs/"
touch "$PROJECT_DIR/docs/.nojekyll"
# Replace the static data, never merge: its file names carry the build's
# version, so old files would pile up.  Unpacking the archive gives docs/
# exactly what the Pages workflow will serve.
rm -rf "$PROJECT_DIR/docs/data" "$PROJECT_DIR/docs/summaries" "$PROJECT_DIR/docs/lmf"
tar -xzf "$SITE_ARCHIVE" -C "$PROJECT_DIR/docs"
# The page loads no database when it has the static data.  One left in docs/
# by an earlier version of this script would be from another build.
rm -f "$PROJECT_DIR/docs/pronoun-cygnet.db.gz" "$PROJECT_DIR/docs/pronoun-provenance.db.gz"
cp "$CYGNET_WORK/web/cygnet.db.gz"     "$PROJECT_DIR/release/pronoun-cygnet.db.gz"
cp "$CYGNET_WORK/web/provenance.db.gz" "$PROJECT_DIR/release/pronoun-provenance.db.gz"

echo "Done: serve docs/ with 'bash run.sh'.  For a release, attach:"
ls -1 "$PROJECT_DIR"/release/omw-pronoun-"$VERSION".tar.xz "$PROJECT_DIR"/release/pronoun-*
