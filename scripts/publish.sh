#!/bin/bash
# Publishes MARKETING_VERSION from project.yml: `make beta NOTES="…"` or `make publish NOTES="…"`.
# Raises the build number, builds with scripts/release.sh, and only once that succeeds commits, pushes main and
# creates the GitHub release. A beta also replaces the appcast of the latest release; a release updates the cask.
# Asks before building; nothing leaves the Mac before you answer "y".
set -euo pipefail

cd "$(dirname "$0")/.."

REPO=DabuSoft-pl/tendbar
TAP="${TAP:-$HOME/Projekty/homebrew-tap}"
CASK=Casks/tendbar.rb
OUT=build/release

fail() { echo "$*" >&2; exit 1; }

KIND="${1:-}"
[[ "$KIND" == beta || "$KIND" == release ]] || fail "Usage: scripts/publish.sh beta|release"
[[ -n "${NOTES:-}" ]] || fail 'Set the release notes: NOTES="…"'
[[ -z "${SKIP_NOTARIZE:-}" && "${SIGN_IDENTITY:-}" != - ]] || fail "A test build cannot be published"

[[ "$(git branch --show-current)" == main ]] || fail "Publish from main"
[[ -z "$(git status --porcelain)" ]] || fail "The working tree is not clean"
[[ "$(git config user.email)" == *@users.noreply.github.com ]] || fail "Set a noreply git email for this public repo"
git fetch -q origin main
git merge-base --is-ancestor origin/main HEAD || fail "main is behind origin/main"

VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)
BUILD=$(($(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\(.*\)"/\1/p' project.yml) + 1))
TAGS=$(gh release list --repo "$REPO" --limit 200 --json tagName --jq '.[].tagName')
! grep -qxF "v$VERSION" <<<"$TAGS" || fail "v$VERSION is already released: raise MARKETING_VERSION in project.yml"

if [[ "$KIND" == beta ]]; then
    LAST=$(awk -v prefix="v$VERSION-beta." 'index($0, prefix) == 1 { n = substr($0, length(prefix) + 1) + 0
        if (n > max) max = n } END { print max + 0 }' <<<"$TAGS")
    BETA=$((LAST + 1))
    TAG="v$VERSION-beta.$BETA"
    TITLE="Tendbar $VERSION beta $BETA"
    MESSAGE="Bump to $VERSION build $BUILD for beta $BETA"
    LATEST=$(gh release view --repo "$REPO" --json tagName --jq .tagName)
else
    BETA=""
    TAG="v$VERSION"
    TITLE="Tendbar $VERSION"
    MESSAGE="Version $VERSION (build $BUILD)"
    [[ -z "$(git -C "$TAP" status --porcelain)" ]] || fail "$TAP is not clean"
    git -C "$TAP" pull -q --ff-only
fi

make test

printf '\n%s (build %s), tag %s\nNotes: %s\nCommits to push:\n' "$TITLE" "$BUILD" "$TAG" "$NOTES"
git log --oneline origin/main..HEAD
echo "  + $MESSAGE"
read -r -p "Build, push and publish? [y/N] " ANSWER || ANSWER=""
[[ "$ANSWER" == y ]] || fail "Nothing published"

# A failed build leaves project.yml as it was.
trap 'git checkout -q -- project.yml' EXIT
sed -i '' "s/^\( *CURRENT_PROJECT_VERSION: *\)\".*\"/\1\"$BUILD\"/" project.yml
BETA="$BETA" make release
git commit -q -m "$MESSAGE" project.yml
trap - EXIT

# From here on a failure is finished by hand: the notes "Wydanie - Tendbar" list each step.
git push -q origin main
shopt -s nullglob
ASSETS=("$OUT"/*.dmg "$OUT"/*.dmg.sha256 "$OUT"/*.delta)
if [[ -n "$BETA" ]]; then
    gh release create "$TAG" --repo "$REPO" --prerelease --target "$(git rev-parse HEAD)" \
        --title "$TITLE" --notes "$NOTES" "${ASSETS[@]}"
    gh release upload "$LATEST" "$OUT/appcast.xml" --clobber --repo "$REPO"
else
    gh release create "$TAG" --repo "$REPO" --target "$(git rev-parse HEAD)" \
        --title "$TITLE" --notes "$NOTES" "${ASSETS[@]}" "$OUT/appcast.xml"
    SHA=$(cut -d ' ' -f 1 "$OUT/Tendbar-$VERSION.dmg.sha256")
    sed -i '' -e "s/^\( *version \)\".*\"/\1\"$VERSION\"/" -e "s/^\( *sha256 \)\".*\"/\1\"$SHA\"/" "$TAP/$CASK"
    git -C "$TAP" commit -q -m "tendbar $VERSION" "$CASK"
    git -C "$TAP" push -q
fi

FEED="https://github.com/$REPO/releases/latest/download/appcast.xml"
for _ in 1 2 3 4 5 6; do
    if curl -fsSL "$FEED" | grep -F "<sparkle:version>$BUILD<" > /dev/null; then
        echo "Published $TITLE: https://github.com/$REPO/releases/tag/$TAG"
        exit 0
    fi
    sleep 10
done
fail "$TAG is published, but the feed does not show build $BUILD yet: check $FEED"
