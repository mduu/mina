#!/usr/bin/env bash
# Publishes the DMG built by scripts/release.sh as a GitHub Release (tag v<version>), with notes listing the
# commits since the previous release. Run it only when you want colleagues to get this version.
#
#   scripts/release.sh && scripts/publish.sh            # build, then publish
#   scripts/publish.sh --draft                          # create a draft release to review on GitHub first
#   scripts/publish.sh --notes <file>                   # what changed for users (Markdown), instead of the commits
#
# Download link for others: https://github.com/mduu/mina/releases/latest
set -euo pipefail
cd "$(dirname "$0")/.."

DRAFT=()
CHANGES=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --draft) DRAFT=(--draft) ;;
    --notes)
      CHANGES="${2:?--notes needs a file}"
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
  shift
done
[[ -z "$CHANGES" || -s "$CHANGES" ]] || { echo "$CHANGES is missing or empty." >&2; exit 1; }

DMG=$(ls .build/release/Mina-*.dmg 2>/dev/null | head -1 || true)
[[ -n "$DMG" ]] || { echo "No DMG in .build/release — run scripts/release.sh first." >&2; exit 1; }
VERSION=$(basename "$DMG" .dmg | sed 's/^Mina-//')
TAG="v$VERSION"

# The DMG must be the build of the checked-out version (not one left over from an earlier build).
HEAD_VERSION=$(git show HEAD:Mina.xcodeproj/project.pbxproj | grep -m1 'MARKETING_VERSION = ' | sed -E 's/.*= ([^;]+);/\1/')
[[ "$VERSION" == "$HEAD_VERSION" ]] || {
  echo "$DMG is version $VERSION, but HEAD is $HEAD_VERSION — run scripts/release.sh first." >&2
  exit 1
}

xcrun stapler validate "$DMG" >/dev/null || { echo "$DMG is not notarized." >&2; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "Commit your changes first." >&2; exit 1; }
git fetch --quiet --tags origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse '@{u}')" ]] || { echo "Push main first." >&2; exit 1; }
if gh release view "$TAG" >/dev/null 2>&1; then echo "Release $TAG exists already." >&2; exit 1; fi

PREVIOUS=$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD 2>/dev/null || true)
RANGE=${PREVIOUS:+$PREVIOUS..}HEAD
NOTES=$(mktemp)
trap 'rm -f "$NOTES"' EXIT
{
  echo "## Install"
  echo
  echo "Download **Mina-$VERSION.dmg**, open it and drag Mina into Applications."
  echo "The AI features need [Claude Code](https://docs.claude.com/en/docs/claude-code)."
  echo
  if [[ -n "$CHANGES" ]]; then
    echo "## What's new${PREVIOUS:+ since $PREVIOUS}"
    echo
    cat "$CHANGES"
  elif [[ -n "$PREVIOUS" ]]; then
    echo "## Changes since $PREVIOUS"
    echo
    git log --no-merges --format='- %s' "$RANGE" | grep -v -E '^- (Bump (version|build number)|README:)' || true
  else
    echo "First published release. See the [README](https://github.com/mduu/mina#readme) for what Mina does."
  fi
} > "$NOTES"

# gh creates the tag on the pushed commit only when the release is created, so a failed upload leaves no tag behind.
gh release create "$TAG" "$DMG" --target "$(git rev-parse HEAD)" --title "Mina $VERSION" --notes-file "$NOTES" \
  ${DRAFT[@]+"${DRAFT[@]}"}
echo "✅ https://github.com/mduu/mina/releases/tag/$TAG"
# The notes as GitHub stores them, to check them at once.
echo
echo "----- Release notes on GitHub -----"
gh release view "$TAG" --json body --jq .body
