#!/bin/bash
#
# update-changelog.sh — drafts a CHANGELOG.md entry for the version in VERSION.
#
# release.sh calls this automatically when CHANGELOG.md has no entry for the
# build being cut. The draft is generated from the commit subjects since the
# previous release tag (merge commits excluded, bucketed into Added/Fixed/
# Changed by commit subject). It is a starting point — edit the entry in
# CHANGELOG.md before releasing if you want it to read better.
#
# You can also run it yourself to review a draft before cutting a release:
#
#   ./update-changelog.sh
#
# If CHANGELOG.md already has an entry for this version, nothing happens.

set -e
cd "$(dirname "$0")"

SHORT_VERSION="$(sed -n '1p' VERSION)"
BUILD="$(sed -n '2p' VERSION)"
VERSION="${SHORT_VERSION}.${BUILD}"
TAG="v${VERSION}"
REPO_URL="https://github.com/skottles/DNS-Swap"
CHANGELOG="CHANGELOG.md"

# Already documented? Then there is nothing to draft.
if grep -q "^## \[.*${VERSION}" "$CHANGELOG"; then
    echo "update-changelog: CHANGELOG.md already has an entry for ${VERSION}; skipping."
    exit 0
fi

# Commits since the previous release tag. If the repo has no tags yet, fall
# back to everything from the first commit.
BASE="$(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD | head -n1)"

ADDED=""
FIXED=""
CHANGED=""
while IFS= read -r line; do
    [ -z "$line" ] && continue
    subject="${line#- }"
    case "$subject" in
        Add*)         ADDED="${ADDED}- ${subject}"$'\n' ;;
        Fix*|Correct*) FIXED="${FIXED}- ${subject}"$'\n' ;;
        *)            CHANGED="${CHANGED}- ${subject}"$'\n' ;;
    esac
done < <(git log --no-merges --format='- %s' "${BASE}..HEAD")

# Strip trailing newlines so sections stack cleanly.
ADDED="${ADDED%$'\n'}"
FIXED="${FIXED%$'\n'}"
CHANGED="${CHANGED%$'\n'}"

if [ -z "$ADDED" ] && [ -z "$FIXED" ] && [ -z "$CHANGED" ]; then
    CHANGED="- Minor release (no notable commits since the previous tag)."
fi

DATE="$(date +%Y-%m-%d)"
ENTRY="## [${VERSION}](${REPO_URL}/releases/tag/${TAG}) — ${DATE}"
if [ -n "$ADDED" ]; then
    ENTRY="${ENTRY}"$'\n'$'\n'"### Added"$'\n'$'\n'"${ADDED}"
fi
if [ -n "$FIXED" ]; then
    ENTRY="${ENTRY}"$'\n'$'\n'"### Fixed"$'\n'$'\n'"${FIXED}"
fi
if [ -n "$CHANGED" ]; then
    ENTRY="${ENTRY}"$'\n'$'\n'"### Changed"$'\n'$'\n'"${CHANGED}"
fi

# Insert the new entry above the first existing version heading; if there are
# no headings yet, append it at the end of the file. (BSD awk cannot take
# multi-line strings via -v, so the old body is staged through a temp file.)
OLD="$(mktemp)"
awk '/^## \[/{f=1} f' "$CHANGELOG" > "$OLD"
TMP="$(mktemp)"
{
    printf '%s\n\n' "$ENTRY"
    cat "$OLD"
} > "$TMP"
rm -f "$OLD"
mv "$TMP" "$CHANGELOG"

echo "update-changelog: drafted entry for ${VERSION} at the top of ${CHANGELOG}."
echo "Review it, then run ./release.sh — it will embed this entry in appcast.xml."