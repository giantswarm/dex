#!/usr/bin/env bash
# Tests for repin.sh, take-candidate.sh and next-release.sh. Each test builds throwaway repositories in a temporary
# directory: `upstream` with release tags, `origin` with the consumed branch,
# and a clone of origin to run repin.sh in.
#
#   scripts/fork/repin_test.sh
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

failed=0
fail() { echo "FAIL: $*" >&2; failed=1; }

commit_file() { # commit_file <file> <content> <message>
  printf '%s\n' "$2" > "$1"
  git add "$1"
  git commit -q -m "$3"
}

# Upstream releases a change that the consumed branch already carries as an
# unchanged copy: go.mod goes v0.49 -> v0.50 -> v0.52 in two commits, both in
# the new release. The re-pin must drop both copies and keep our own patch.
# Before the fix, the copy of the first commit conflicted with the release.
test_drops_carried_commits_that_the_release_contains() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN

  # Arrange
  setup_released_copies "$tmp"

  # Act
  local status
  status=$(run_repin "$tmp")

  # Assert
  [ "$status" -eq 0 ] || fail "repin.sh exited $status, want 0: $(cat "$tmp/out" "$tmp/report.md" 2>/dev/null)"
  grep -qx 'status=rebased' "$tmp/report.env" || fail "want status=rebased in report.env: $(cat "$tmp/report.env")"
  local replayed
  replayed=$(git -C "$tmp/work" log --format=%s v1.0.1..sync/test 2> /dev/null || true)
  [ "$replayed" = 'feat: our patch' ] || fail "want only 'feat: our patch' on top of v1.0.1, got: ${replayed:-nothing}"
  grep -q 'merged upstream as' "$tmp/report.md" || fail "want the report to name the dropped copies as merged upstream"
}

# Builds upstream (v1.0.0, then v1.0.1 = two go.mod bumps), origin with the
# consumed branch giantswarm = v1.0.0 + our patch + copies of both bumps +
# whatever the caller adds in "$tmp/seed", and a clone in "$tmp/work".
setup_released_copies() { # setup_released_copies <tmp> <extra commands for the seed>
  local tmp=$1 extra=${2:-true}
  git init -q -b master "$tmp/upstream"
  (
    cd "$tmp/upstream"
    commit_file go.mod 'tools v0.49' 'initial'
    git tag v1.0.0
    commit_file go.mod 'tools v0.50' 'bump tools to v0.50'
    commit_file go.mod 'tools v0.52' 'bump tools to v0.52'
    git tag v1.0.1
  )
  git clone -q "$tmp/upstream" "$tmp/seed"
  (
    cd "$tmp/seed"
    git switch -q -c giantswarm v1.0.0
    commit_file ours.txt 'our patch' 'feat: our patch'
    git cherry-pick v1.0.0..v1.0.1 > /dev/null
    eval "$extra"
  )
  git clone -q --bare "$tmp/seed" "$tmp/origin.git"
  git clone -q "$tmp/origin.git" "$tmp/work"
  git -C "$tmp/work" remote add upstream "$tmp/upstream"
}

run_repin() { # run_repin <tmp>: runs repin.sh in "$tmp/work", prints its exit code
  local status=0
  (cd "$1/work" && UPSTREAM_REF=v1.0.1 CANDIDATE=sync/test REPORT="$1/report.md" REPORT_ENV="$1/report.env" \
    "$here/repin.sh" > "$1/out" 2>&1) || status=$?
  echo "$status"
}

# Git computes no patch id for a commit without changes. An empty carried
# commit must be replayed like any other, not break the lookup by patch id.
test_keeps_an_empty_carried_commit() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN

  # Arrange
  setup_released_copies "$tmp" "git commit -q --allow-empty -m 'chore: empty marker'"

  # Act
  local status
  status=$(run_repin "$tmp")

  # Assert
  [ "$status" -eq 0 ] || fail "empty commit: repin.sh exited $status, want 0: $(cat "$tmp/out")"
  local replayed
  replayed=$(git -C "$tmp/work" log --format=%s v1.0.1..sync/test 2> /dev/null | tr '\n' '|' || true)
  [ "$replayed" = 'chore: empty marker|feat: our patch|' ] || fail "empty commit: want our patch and the empty marker on top of v1.0.1, got: ${replayed:-nothing}"
}

# An amend! commit that only rewords a carried commit has no changes either.
# It is folded into its commit, and the report must not break on it.
test_folds_an_amend_that_only_rewords() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN

  # Arrange
  setup_released_copies "$tmp" "GIT_EDITOR=\"sed -i '3s/.*/feat: our patch, reworded/'\" git commit -q --fixup=reword:HEAD~2"

  # Act
  local status
  status=$(run_repin "$tmp")

  # Assert
  [ "$status" -eq 0 ] || fail "amend!: repin.sh exited $status, want 0: $(cat "$tmp/out")"
  local replayed
  replayed=$(git -C "$tmp/work" log --format=%s v1.0.1..sync/test 2> /dev/null | tr '\n' '|' || true)
  [ "$replayed" = 'feat: our patch, reworded|' ] || fail "amend!: want only the reworded patch on top of v1.0.1, got: ${replayed:-nothing}"
}

# With rebase.abbreviateCommands, git writes `p` instead of `pick` in the todo
# list. Someone running a manual re-pin may have it set.
test_drops_released_commits_with_abbreviated_commands() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN

  # Arrange
  setup_released_copies "$tmp"
  git -C "$tmp/work" config rebase.abbreviateCommands true

  # Act
  local status
  status=$(run_repin "$tmp")

  # Assert
  [ "$status" -eq 0 ] || fail "abbreviateCommands: repin.sh exited $status, want 0: $(cat "$tmp/out")"
}

# A carried commit of our own that changes the same line as the new release
# still stops the re-pin with a conflict that names it.
test_reports_a_conflicting_carried_commit() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN

  # Arrange
  git init -q -b master "$tmp/upstream"
  (
    cd "$tmp/upstream"
    commit_file go.mod 'tools v0.49' 'initial'
    git tag v1.0.0
    commit_file go.mod 'tools v0.52' 'bump tools to v0.52'
    git tag v1.0.1
  )
  git clone -q "$tmp/upstream" "$tmp/seed"
  (
    cd "$tmp/seed"
    git switch -q -c giantswarm v1.0.0
    commit_file go.mod 'tools v0.49-ours' 'feat: our change to go.mod'
  )
  git clone -q --bare "$tmp/seed" "$tmp/origin.git"
  git clone -q "$tmp/origin.git" "$tmp/work"
  cd "$tmp/work"
  git remote add upstream "$tmp/upstream"

  # Act
  local status=0
  UPSTREAM_REF=v1.0.1 CANDIDATE=sync/test REPORT="$tmp/report.md" REPORT_ENV="$tmp/report.env" \
    "$here/repin.sh" > "$tmp/out" 2>&1 || status=$?

  # Assert
  [ "$status" -eq 2 ] || fail "repin.sh exited $status, want 2: $(cat "$tmp/out")"
  grep -qx 'status=conflict' "$tmp/report.env" || fail "want status=conflict in report.env: $(cat "$tmp/report.env")"
  grep -qx 'conflict_subject=feat: our change to go.mod' "$tmp/report.env" || fail "want the conflict to name our commit: $(cat "$tmp/report.env")"
}

# Builds upstream with v1.0.0 on master, the patch release v1.0.1 on its own
# branch, and one more commit on master. The consumed branch sits on v1.0.1.
setup_master_line() { # setup_master_line <tmp> <extra commands for upstream's master>
  local tmp=$1 extra=${2:-true}
  git init -q -b master "$tmp/upstream"
  (
    cd "$tmp/upstream"
    mkdir -p cmd/dex
    # shellcheck disable=SC2016
    commit_file cmd/dex/config.go 'A string `json:"allowedAudiences"`' 'initial'
    git tag v1.0.0
    git switch -q -c v1.0.x
    commit_file fix.txt 'fix' 'fix: a bug'
    git tag v1.0.1
    git switch -q master
    commit_file new.txt 'new' 'feat: something new'
    eval "$extra"
  )
  git clone -q "$tmp/upstream" "$tmp/seed"
  (
    cd "$tmp/seed"
    git switch -q -c giantswarm v1.0.1
    commit_file ours.txt 'our patch' 'feat: our patch'
  )
  git clone -q --bare "$tmp/seed" "$tmp/origin.git"
  git clone -q "$tmp/origin.git" "$tmp/work"
  git -C "$tmp/work" remote add upstream "$tmp/upstream"
}

run_script() { # run_script <tmp> <script> [VAR=value...]: runs it in "$tmp/work", prints its exit code
  local tmp=$1 script=$2 status=0
  shift 2
  (cd "$tmp/work" && env CANDIDATE=sync/test REPORT="$tmp/report.md" REPORT_ENV="$tmp/report.env" "$@" \
    "$here/$script" > "$tmp/out" 2>&1) || status=$?
  echo "$status"
}

land() { # land <tmp>: makes the candidate the consumed branch, as the sync does
  git -C "$1/work" push -q --force origin sync/test:refs/heads/giantswarm
}

test_moves_from_a_patch_release_onto_master() {
  local tmp status
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN
  setup_master_line "$tmp"

  status=$(run_script "$tmp" repin.sh)

  [ "$status" -eq 0 ] || fail "master: repin.sh exited $status, want 0: $(cat "$tmp/out")"
  local master
  master=$(git -C "$tmp/upstream" rev-parse master)
  grep -qx 'pin_tag=v1.0.1' "$tmp/report.env" || fail "master: want the previous pin v1.0.1: $(cat "$tmp/report.env")"
  grep -qx "target_tag=master-${master:0:7}" "$tmp/report.env" || fail "master: want the new pin named after its commit: $(cat "$tmp/report.env")"
  ! grep -q '^review=' "$tmp/report.env" || fail "master: want no review without a breaking change: $(cat "$tmp/report.md")"
  [ "$(git -C "$tmp/work" log --format=%s "$master..sync/test")" = 'feat: our patch' ] || fail "master: want only our patch on top of master"

  land "$tmp"
  status=$(run_script "$tmp" repin.sh)
  grep -qx 'status=up-to-date' "$tmp/report.env" || fail "master: want a second run to do nothing: $(cat "$tmp/report.env" "$tmp/out")"
}

test_names_releases_after_the_next_minor_on_master() {
  local tmp
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN
  setup_master_line "$tmp"
  next() { (cd "$tmp/work" && "$here/next-release.sh" "$1"); }
  git -C "$tmp/work" fetch -q --tags upstream

  [ "$(next origin/giantswarm)" = 'tag=v1.0.1-gs.1' ] || fail "releases: on v1.0.1 got $(next origin/giantswarm)"
  run_script "$tmp" repin.sh > /dev/null
  [ "$(next sync/test)" = 'tag=v1.1.0-gs.1' ] || fail "releases: on master got $(next sync/test)"
  git -C "$tmp/work" tag v1.1.0-gs.1 sync/test
  land "$tmp"

  # Upstream releases v1.1.0: the line keeps counting on it.
  (cd "$tmp/upstream" && commit_file more.txt 'more' 'feat: more' && git tag v1.1.0)
  run_script "$tmp" repin.sh > /dev/null
  grep -qx 'target_tag=v1.1.0' "$tmp/report.env" || fail "releases: want the pin named v1.1.0: $(cat "$tmp/report.env")"
  [ "$(next sync/test)" = 'tag=v1.1.0-gs.2' ] || fail "releases: on v1.1.0 got $(next sync/test)"
}

test_asks_for_a_review_of_breaking_changes() {
  local tmp change want
  while IFS='|' read -r change want; do
    tmp=$(mktemp -d)
    setup_master_line "$tmp" "$change"
    [ "$(run_script "$tmp" repin.sh)" -eq 0 ] || fail "review: repin.sh failed: $(cat "$tmp/out")"
    grep -qx 'review=true' "$tmp/report.env" || fail "review: want review=true after: $change"
    grep -qF -- "$want" "$tmp/report.md" || fail "review: want '$want' in the report: $(cat "$tmp/report.md")"
    rm -rf "$tmp"
  done << 'EOF'
commit_file a.txt a 'fix(oidc)!: enforce the list'|fix(oidc)!: enforce the list
commit_file a.txt a "$(printf 'fix: stricter\n\nBREAKING CHANGE: rejects more')"|fix: stricter
commit_file cmd/dex/config.go 'A string `json:"audiences"`' 'refactor: one entry per audience'|configuration key gone: `allowedAudiences`
EOF
}

test_never_moves_back() {
  local tmp ref
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN
  setup_master_line "$tmp"
  local old
  old=$(git -C "$tmp/upstream" rev-parse master)
  (cd "$tmp/upstream" && commit_file more.txt 'more' 'feat: more')
  run_script "$tmp" repin.sh > /dev/null
  land "$tmp"

  for ref in v1.0.0 v1.0.1 latest "$old"; do
    [ "$(run_script "$tmp" repin.sh UPSTREAM_REF="$ref")" -eq 1 ] || fail "back: want ${ref} refused"
    grep -q 'only moves forward' "$tmp/out" || fail "back: want the reason for ${ref}: $(cat "$tmp/out")"
  done
}

test_refuses_a_target_outside_upstream() {
  local tmp ref
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN
  setup_master_line "$tmp"

  for ref in v9.9.9 giantswarm "$(git -C "$tmp/seed" rev-parse giantswarm)"; do
    [ "$(run_script "$tmp" repin.sh UPSTREAM_REF="$ref")" -eq 1 ] || fail "outside: want ${ref} refused: $(cat "$tmp/out")"
  done
}

# A candidate that waited for a review lands at the commit it was made for,
# although upstream's master has moved on.
test_takes_a_candidate_on_a_master_commit() {
  local tmp target
  tmp=$(mktemp -d)
  trap 'cd /; rm -rf "$tmp"' RETURN
  setup_master_line "$tmp"
  run_script "$tmp" repin.sh > /dev/null
  target=$(git -C "$tmp/upstream" rev-parse master)
  git -C "$tmp/work" push -q origin sync/test
  git -C "$tmp/work" checkout -q --detach
  (cd "$tmp/upstream" && commit_file more.txt 'more' 'feat: more')
  # take-candidate.sh runs hunks.py from the checkout.
  mkdir -p "$tmp/work/scripts/fork" && cp "$here/hunks.py" "$tmp/work/scripts/fork/"

  [ "$(run_script "$tmp" take-candidate.sh UPSTREAM_REF="$target")" -eq 0 ] || fail "candidate: want it taken: $(cat "$tmp/out" "$tmp/report.md")"
  grep -qx 'status=rebased' "$tmp/report.env" || fail "candidate: want status=rebased: $(cat "$tmp/report.env")"
  [ "$(run_script "$tmp" take-candidate.sh UPSTREAM_REF=master)" -eq 1 ] || fail "candidate: want it refused for a newer master"
}

test_drops_carried_commits_that_the_release_contains
test_reports_a_conflicting_carried_commit
test_keeps_an_empty_carried_commit
test_folds_an_amend_that_only_rewords
test_drops_released_commits_with_abbreviated_commands
test_moves_from_a_patch_release_onto_master
test_names_releases_after_the_next_minor_on_master
test_asks_for_a_review_of_breaking_changes
test_never_moves_back
test_refuses_a_target_outside_upstream
test_takes_a_candidate_on_a_master_commit

[ "$failed" -eq 0 ] && echo "ok repin_test.sh"
exit "$failed"
