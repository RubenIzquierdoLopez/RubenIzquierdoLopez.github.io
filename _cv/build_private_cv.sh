#!/usr/bin/env bash
# Build the PRIVATE CV: the public CV plus links from each item to its supporting
# documents, which are embedded as an appendix.
#
#   Mapping:  CV_documents/evidence.yml
#   Output:   CV_documents/CV_with_supporting_documents.pdf
#
# CV_documents/ and _cv/private/ are git-ignored and excluded from Jekyll: never commit or publish them.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCS="$ROOT/CV_documents"
BUILD="$ROOT/_cv/private"
OUTPUT="$DOCS/CV_with_supporting_documents.pdf"

for dir in /opt/homebrew/opt/ruby/bin /usr/local/opt/ruby/bin "$HOME/.rbenv/shims" "$HOME/.asdf/shims"; do
  [ -d "$dir" ] && PATH="$dir:$PATH"
done
for dir in "$HOME/Library/TinyTeX/bin/universal-darwin" /Library/TeX/texbin; do
  [ -d "$dir" ] && PATH="$PATH:$dir"
done
export PATH

[ -f "$DOCS/evidence.yml" ] || { echo "Missing $DOCS/evidence.yml"; exit 1; }
# Refuse to build if the private material could end up in git.
{ git -C "$ROOT" check-ignore -q "$DOCS/evidence.yml" && git -C "$ROOT" check-ignore -q "$BUILD/x"; } || { echo "CV_documents/ or _cv/private/ is not git-ignored: aborting."; exit 1; }

cd "$ROOT/_cv"
ruby build_cv.rb --evidence "$DOCS/evidence.yml" --output "$BUILD/cv-data.tex"
# Two passes so that the links and bookmarks resolve.
for pass in 1 2; do
  lualatex -interaction=nonstopmode -halt-on-error -output-directory="$BUILD" -jobname=cv-private \
    "\def\CVDataFile{$BUILD/cv-data.tex}\input{main.tex}" > "$BUILD/lualatex.out" \
    || { tail -30 "$BUILD/lualatex.out"; echo "LaTeX failed: see $BUILD/cv-private.log"; exit 1; }
done
cp -f "$BUILD/cv-private.pdf" "$OUTPUT"
echo "Private CV: $OUTPUT"
