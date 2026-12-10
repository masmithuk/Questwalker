#!/usr/bin/env bash
# Checks a release is ready, then (with --release) makes it.
#
#   scripts/release-check.sh            check only, and print the release command
#   scripts/release-check.sh --release  check, then create the GitHub release
#
# Run it before every release, from any terminal or session. It stops when:
#   - there are uncommitted changes, or you're not on main
#   - CHANGELOG.md has no entry for the version in Questwalker.toc
#   - main on GitHub isn't the commit you're on (not pushed yet, or behind)
#   - that version's tag already exists on GitHub
# The release targets the exact commit it checked, not "main", so the tag
# can't land on an older commit (as 0.9.29 and 0.9.30 first did: both were
# tagged on GitHub while their commits were still only on this machine).
set -euo pipefail

cd "$(dirname "$0")/.."
addon=Questwalker
fail() { echo "Not ready to release: $*" >&2; exit 1; }

version=$(sed -n 's/^## Version: *//p' "$addon.toc" | tr -d '\r')
[ -n "$version" ] || fail "no '## Version:' line in $addon.toc."
grep -q "^## \[$version\]" CHANGELOG.md || fail "CHANGELOG.md has no '## [$version]' entry."
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "uncommitted changes. Commit them first."
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" = main ] || fail "on branch '$branch'. Releases come from main."

git fetch --quiet origin || fail "couldn't reach GitHub to check main."
head=$(git rev-parse HEAD)
remote=$(git rev-parse origin/main)
if [ "$head" != "$remote" ]; then
  ahead=$(git rev-list --count origin/main..HEAD)
  behind=$(git rev-list --count HEAD..origin/main)
  [ "$ahead" -eq 0 ] || fail "$ahead commit(s) on your main aren't on GitHub. Push first: git push origin main"
  fail "your main is $behind commit(s) behind GitHub. Pull first: git pull origin main"
fi

for tag in "$version" "v$version"; do
  if git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1; then
    fail "tag $tag already exists on GitHub. Bump the version, or if that release is broken, delete it first:
  gh release delete $tag --cleanup-tag --yes"
  fi
done

cmd=(gh release create "v$version" --target "$head" --title "$addon $version" --notes "")
echo "Ready: $addon $version, commit ${head:0:7}, is on GitHub's main."
if [ "${1:-}" = "--release" ]; then
  "${cmd[@]}"
  echo "Released v$version. The Release workflow packages it and uploads it to CurseForge."
else
  echo "Release it with: scripts/release-check.sh --release"
fi
