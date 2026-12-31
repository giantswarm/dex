# The Giant Swarm Dex line

This repository is the Dex that Giant Swarm runs through [dex-app](https://github.com/giantswarm/dex-app): a commit of upstream [dexidp/dex](https://github.com/dexidp/dex)'s `master`, plus the patches listed below. Every patch that upstream merges is dropped here on the next re-pin.

| | |
|---|---|
| Consumed branch | `giantswarm`, the upstream commit at the pin plus one commit per patch, and the default branch. Our release tags are cut from it. Every push to it needs a passing `ci-ok`, and only the sync's HeraldBot App may push to it without a pull request (the rulesets `devctl: line gate` and `devctl: default branch`, declared in `repositories/team-shield.yaml` of giantswarm/github). |
| Old fork | The old fork was upstream `v2.43.1` plus our changes, on a branch `main` that is now deleted. Its tags, like `v2.43.3`, and their images still exist. The stable dex-app release uses that image until dex-app ships the image from `giantswarm` as a stable release. If the old line needs a fix, make a branch from `v2.43.3`. |
| Mirror | `master`, the `v*` branches and upstream's tags, read-only copies of upstream. Never commit to them. |
| Upstream pin | the upstream commit `giantswarm` sits on: `git merge-base origin/giantswarm origin/master`, or a release tag when the branch sits on a patch release, which is not on `master`. The newest row of `re-pins.md` on the `ledger` branch names it. |
| Tracking | giantswarm/giantswarm#34224 (the fork), giantswarm/giantswarm#38017 (sending the token exchange fixes upstream) |

## Carried commits

| Carried commit (subject) | Why we need it | Upstream |
|---|---|---|
| `refactor(server): verify issued tokens in the token issuer` | one verification for userinfo, introspection and token exchange; the next rows build on it | dexidp/dex#5380, open |
| `fix(server): refuse tokens of an ended session at userinfo` | a token of an ended session is refused in userinfo and ID-JAG requests | dexidp/dex#5397, draft, needs dexidp/dex#5380 |
| `fix(server): do not drop act and may_act in token exchange` | an exchange must not lose the actor a subject token names | dexidp/dex#5398, open |
| `feat(server): delegation in token exchange` | the issued token names the agent or service that acts for the person (giantswarm/giantswarm#36699) | dexidp/dex#5399, draft, needs dexidp/dex#5398; the DEP dexidp/dex#5119 is approved |
| `fix(server): refuse a delegated subject whose scope is not a string` | belongs to the row above, kept apart for its author | dexidp/dex#5399, second commit. Upstream squashes both, so the re-pin may stop on them: drop both by hand |
| `feat(server): exchange a Dex-issued token with an actor token` | a service that received a delegated token exchanges it again for the next one | dexidp/dex#5400, draft, needs dexidp/dex#5380, dexidp/dex#5397 and dexidp/dex#5399 |
| `feat(server): name the actor in an ID-JAG` | a backend behind its own authorization server sees the actor too (giantswarm/giantswarm#39102) | dexidp/dex#5401, draft, needs dexidp/dex#5400 |
| `feat(server): put the connector ID in front of groups in issued tokens` | our identity providers and a customer's share one Dex, and `oidcGroupsPrefix: true` keeps their group names apart (`giantswarm-ad:<group>`, `customer:<group>`). dex-app turns it on. Our RBAC bindings and Kyverno policies use the prefixed names | fork-only. Token exchange never adds the prefix, so a subject token Dex issued does not get it twice. Upstream's `modifyGroupNames` prefix exists only for the `oidc` connector type, and our `microsoft` and `github` connectors can't use it |
| `feat(connector/oidc): carry the token exchange audience check (#112)` | an Agent's token is exchanged through an oidc connector that must accept only tokens addressed to it: without the check, an actor token minted for another audience, or a person's hub token passed through the remote agents connector, is exchanged as an Agent (giantswarm/giantswarm#36699). It covers actor tokens too | dexidp/dex#5165, open (issue dexidp/dex#4397); drop on the re-pin after it merges |
| `fix(server): require a client to list client_credentials` | a client may use `client_credentials` only when its `grantTypes` lists it, so our existing login clients, which list no grants, can't mint application tokens once the server enables `client_credentials` | fork-only. Upstream decided in dexidp/dex#5210 to keep the list optional. dex-app sets the login grants for built-in and public clients, but not for a confidential extra client. Drop once dex-app refuses such a client without `grantTypes` when `client_credentials` is enabled |

The delegation commits come first, on `master` itself, and are the same as in the upstream pull requests. When one merges unchanged, the next re-pin drops it.

## What is published

CircleCI (`.circleci/config.yml`) builds the image `gsoci.azurecr.io/giantswarm/dex/dex` for amd64 and arm64:

- On every push to `giantswarm` it publishes a dev build, tagged with a dev version like `2.46.2-r91661b28t20261105152745h24f495b`. It names the next patch version, then the commit.
- On every release tag `vX.Y.Z-gs.N` it publishes that version, like `2.46.1-gs.1`. The in-China runner then copies it to the Aliyun registry (`giantswarm-registry.cn-shanghai.cr.aliyuncs.com/giantswarm/dex/dex`), which installations in China pull through. Dev builds are not copied.
- On every other branch, like pull requests and `sync/**` branches, it builds both images and publishes nothing.

Note that the image name is `giantswarm/dex/dex`, not `giantswarm/dex`. retagger copies upstream's images to `giantswarm/dex`, so that name holds upstream Dex without our patches.

## Release scheme

Our versions are an upstream version plus `-gs.N`. On an upstream release it's that release: `v2.46.1-gs.1` is our first release on top of upstream `v2.46.1`. On a later commit of `master` it's the next minor, as upstream names its own unreleased builds: after `v2.46.0` that's `v2.47.0-gs.N`. When upstream releases `v2.47.0`, we keep counting. Upstream never uses `-gs.N`, so the tags the mirror copies from upstream never clash with ours.

Releases are cut automatically. On every push to `giantswarm`, `.github/workflows/fork-release.yaml` tags the next release with `scripts/fork/next-release.sh`:

- A re-pin or a merged pull request gets the next number, like `-gs.2`.
- The first push on a new upstream version gets `-gs.1`.
- A push that only changes Markdown files, `.github` or `scripts/fork` gets no release, because none of them go into the image.

If you ever need a release by hand, tag the head of `giantswarm` with the next free number and push the tag:

```bash
git tag v2.46.1-gs.2 origin/giantswarm
git push origin v2.46.1-gs.2
```

Note that gitsemver only takes `vX.Y.Z-gs.N` as a release version when `GS_GIT_TAG_SUFFIX` is `gs`. This is set as an environment variable in the CircleCI project settings of giantswarm/dex, not in the repository. Without it the tag pipeline builds a dev version.

Note also that `-gs.N` is a semver pre-release, so `2.46.1-gs.1` sorts below `2.46.1`. That's fine here, because upstream's `2.46.1` never exists in `giantswarm/dex/dex`.

## Re-pin

A re-pin moves `giantswarm` onto a newer upstream commit and replays our commits on top. The workflow `.github/workflows/sync-upstream.yaml` does it every Monday at 05:00 UTC, onto the head of upstream's `master`. Upstream's minor releases are months apart, so we don't wait for them. If `master` has no new commit, the run does nothing. You can also start it by hand, with the inputs `upstream_ref` (`master`, a commit on it, a release tag like `v2.47.0`, or `latest` for the newest release), `dry_run` and `mirror_only`. A run you start is a dry run unless you set `dry_run` to false. The Monday run is a real one.

Note that GitHub starts scheduled and dispatched runs only from the default branch, which is `giantswarm`.

One run does this:

1. It copies upstream's `master`, its `v*` branches and its tags into this repository (`scripts/fork/mirror.sh`). Then it cancels the upstream workflows that this push starts (`scripts/fork/mirror-quiet.sh`). See "The mirror".
2. It replays our commits onto the upstream commit in a new branch `sync/upstream-<date>-<pin>` (`scripts/fork/repin.sh`). Our commits are the ones between the pin and the head of `giantswarm`. A commit that upstream has merged in the meantime drops out, and the report names the upstream commit it landed as. Then `scripts/fork/hunks.py` checks that every line our commits change is still there. If a change is missing, the run stops and names the commit, the file and the place.
3. It pushes the new branch as the org's heraldbot GitHub App. `fork-ci.yaml` runs `make test`, `make lint` and the tests of the fork scripts (`scripts/fork/repin_test.sh`) on it, and the sync waits for its `ci-ok` check.
4. If `ci-ok` passes, it force-pushes the new branch onto `giantswarm`, deletes the new branch, and adds a row to `re-pins.md` on the `ledger` branch.
5. If one of our commits conflicts with upstream, or `ci-ok` fails, nothing is pushed to `giantswarm`. Instead the run opens a pull request against `giantswarm` that names the commit and the files, or the failed check. Finish the re-pin by hand (see "Manual re-pin"), then close that pull request. Don't merge it.

A re-pin only moves forward. The scripts refuse a target that's older than the pin.

### Breaking changes

A re-pin doesn't land by itself when upstream made a breaking change since the pin: a commit marked `!` or `BREAKING CHANGE`, or a configuration key that is gone. Dex ignores a key it doesn't know, so a renamed key passes every check and turns its feature off.

The run then opens a pull request that names the changes, after `ci-ok` passed. Check what they mean for dex-app and our installations. To land it, start the workflow with that branch as `candidate`, the commit the pull request names as `upstream_ref`, and `dry_run` off. Don't merge the pull request.

After a re-pin that dropped a commit, remove its row from the table above in a pull request.

### Manual re-pin

If the workflow stops on a conflict, do the same steps by hand:

```bash
git clone https://github.com/giantswarm/dex && cd dex
git switch giantswarm
git remote add upstream https://github.com/dexidp/dex.git
git fetch upstream master
TARGET=$(git rev-parse upstream/master)
PIN=$(. scripts/fork/releases.sh && pinned_commit origin/giantswarm)
UPSTREAM_REF=$TARGET CANDIDATE=sync/upstream-$(date -u +%Y%m%d)-${TARGET:0:7}-manual scripts/fork/repin.sh
```

To re-pin onto another commit or a release tag, set `TARGET` to it. `repin.sh` exits with 2 on a conflict and writes `repin-report.md`. Then:

1. Rebase by hand and fix the conflict in the commit the report names: `git rebase --onto "$TARGET" "$PIN"`.
2. Check that no change got lost: `scripts/fork/hunks.py "$PIN" origin/giantswarm HEAD`.
3. Run `make test` and `make lint`.
4. Push the result to a `sync/**` branch. `fork-ci.yaml` runs on it.
5. Start the workflow with that branch as `candidate` and `$TARGET` as `upstream_ref`. The workflow checks the branch with `scripts/fork/take-candidate.sh`, waits for `ci-ok` and lands it the same way as its own re-pins. Nobody force-pushes `giantswarm` by hand.

If the re-pin drops or reworks one of our changes on purpose, name it in the input `accept_hunks`, as `hunks.py` prints it.

### The mirror

`master`, the `v*` branches and the tags are read-only copies of upstream. Never commit to them. `mirror.sh` only moves them forward and never deletes one. If a copied branch was changed, the run stops. Restore the branch with `git push --force-with-lease=refs/heads/<branch> origin upstream/<branch>:<branch>`, then start the workflow again.

The old fork's own tags (`v2.43.2`, `v2.43.3`) look like upstream versions that upstream never released. If upstream ever releases a tag with the same name, `mirror.sh` stops and names it, instead of overwriting either one.

The mirror is pushed with the heraldbot App's token, because GitHub refuses a push with the workflow's own token when it adds or changes a file under `.github/workflows`, and upstream's commits do that.

## Ledger

The `ledger` branch has no shared history with the code. The sync adds one row to `re-pins.md` there for each re-pin it lands. A re-pin that stopped is a pull request, not a row.
