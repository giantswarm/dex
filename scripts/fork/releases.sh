# shellcheck shell=bash
# The upstream pin, sourced by repin.sh, take-candidate.sh and next-release.sh
# (FORK.md, "Re-pin"). The consumed branch sits on a commit of upstream's
# master, or on an upstream release tag vX.Y.Z, plus the carried commits. Our
# own release tags vX.Y.Z-gs.N and upstream's prereleases have a `-`, so they
# are never a pin.

is_release() { [[ $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

# The newest upstream release by version. Upstream cuts patch releases on v*.x
# branches, so the newest by date can be a patch of an older minor.
newest_release() {
  git tag -l 'v[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1
}

# upstream_master: the ref of upstream's master, or of our mirror of it in a
# clone without an upstream remote.
upstream_master() {
  local ref
  for ref in "refs/remotes/${UPSTREAM_REMOTE:-upstream}/master" refs/remotes/origin/master; do
    if git rev-parse -q --verify "$ref" > /dev/null; then echo "$ref"; return; fi
  done
  echo "no upstream master in this clone: fetch upstream, or the mirror origin/master" >&2
  return 1
}

# nearest_release <commit>: the nearest upstream release tag in its history.
nearest_release() {
  local tag
  tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude '*-*' "$1")
  is_release "$tag" || { echo "the nearest tag below $1 is ${tag}, not an upstream release vX.Y.Z" >&2; return 1; }
  echo "$tag"
}

# pinned_commit <commit>: the upstream commit a commit of the consumed branch
# sits on. A patch release is not on upstream's master, so a line based on one
# is pinned to its tag. Any other line is pinned to where it left master.
pinned_commit() {
  local tag master
  tag=$(nearest_release "$1") || return
  master=$(upstream_master) || return
  if git merge-base --is-ancestor "$tag" "$master"; then
    git merge-base "$1" "$master"
  else
    git rev-parse "${tag}^{commit}"
  fi
}

# line_version <pin>: the upstream version our releases on that pin are named
# after: the release itself, or for a commit after it the next minor, as
# upstream names its own unreleased builds.
line_version() {
  local tag major minor
  tag=$(nearest_release "$1") || return
  if [ "$(git rev-parse "${tag}^{commit}")" = "$(git rev-parse "$1^{commit}")" ]; then
    echo "$tag"
    return
  fi
  IFS=. read -r major minor _ <<< "$tag"
  echo "${major}.$((minor + 1)).0"
}

# pin_name <pin>: vX.Y.Z for a release, master-<sha> for any other commit.
pin_name() {
  local version
  version=$(line_version "$1") || return
  if [ "$(git rev-parse -q --verify "refs/tags/${version}^{commit}" || true)" = "$(git rev-parse "$1^{commit}")" ]; then
    echo "$version"
  else
    echo "master-$(git rev-parse --short=7 "$1")"
  fi
}

# resolve_target <ref>: the commit of an upstream release tag, of `latest` (the
# newest release), of `master`, or of a commit on upstream's master.
resolve_target() {
  local ref=$1 commit master
  master=$(upstream_master) || return
  case $ref in
    master) git rev-parse "$master"; return ;;
    latest) ref=$(newest_release) ;;
  esac
  if is_release "$ref"; then
    git rev-parse -q --verify "refs/tags/${ref}^{commit}" || { echo "${ref} is not an upstream release" >&2; return 1; }
    return
  fi
  if [[ $ref =~ ^[0-9a-f]{7,40}$ ]] && commit=$(git rev-parse -q --verify "${ref}^{commit}") \
    && git merge-base --is-ancestor "$commit" "$master"; then
    echo "$commit"
    return
  fi
  echo "${ref} is not an upstream release tag vX.Y.Z, master, or a commit on upstream's master" >&2
  return 1
}

# moves_back <target> <pin>: the target is older than the pin.
moves_back() {
  local target_version pin_version
  [ "$1" != "$2" ] || return 1
  ! git merge-base --is-ancestor "$1" "$2" || return 0
  target_version=$(line_version "$1") && pin_version=$(line_version "$2") || return 0
  [ "$target_version" != "$pin_version" ] \
    && [ "$(printf '%s\n%s\n' "$target_version" "$pin_version" | sort -V | head -n 1)" = "$target_version" ]
}

# config_keys <commit>: every JSON key of Dex's configuration types.
config_keys() {
  { git grep -hoE 'json:"[^",]+' "$1" -- cmd/dex/config.go server storage/storage.go connector ':(exclude,glob)**/*_test.go' || true; } \
    | sed 's/^json:"//' | sort -u
}

# review_reasons <pin> <target>: why a person must look at the re-pin before it
# lands, as a markdown list, or nothing. Dex ignores a configuration key it does
# not know, so a removed key passes every check and turns its feature off.
review_reasons() {
  local commit key
  while read -r commit; do
    # shellcheck disable=SC2016
    printf -- '- breaking change: `%s` %s\n' "$(git rev-parse --short=7 "$commit")" "$(git show -s --format=%s "$commit")"
  done < <(git rev-list --no-merges -E --grep='^BREAKING[ -]CHANGE' --grep='^[a-z]+(\([^)]*\))?!:' "$1..$2")
  while read -r key; do
    # shellcheck disable=SC2016
    printf -- '- configuration key gone: `%s`\n' "$key"
  done < <(comm -23 <(config_keys "$1") <(config_keys "$2"))
}
