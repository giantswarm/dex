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
| `feat(server): restrict grant types per client` | enabling `client_credentials` for one application must not enable it for every confidential client, so each client lists the grants it may use | upstream commit `8e0b3e97` on `master` (dexidp/dex#5210), not released yet; drop on the upstream release carrying it. Our commit also holds the opt-in of the next row, so the re-pin may stop on it: drop it there by hand. The re-pin onto the first release carrying upstream `8b18c896` (dexidp/dex#5096) must drop this commit's duplicate client in `TestHandleDeviceCode`, or `ci-ok` fails with "ID already exists" |
| `fix(server): require client credentials opt-in and recheck client grant policy` | a client may use `client_credentials` only when its `grantTypes` lists it, so our existing login clients, which list no grants, can't mint application tokens once the server enables `client_credentials` | fork-only. Upstream decided in dexidp/dex#5210 to keep the list optional: an omitted or empty `grantTypes` allows every grant the server enables, `client_credentials` included. dex-app sets the login grants for built-in and public clients, but not for a confidential extra client. Drop once dex-app refuses such a client without `grantTypes` when `client_credentials` is enabled. Until then, keep it as its own commit when the row above is dropped |
| `fix(server): require implicit for authorization endpoint tokens and match the device callback exactly` | `code id_token` and tokens requested on the device callback must not skip a client's `implicit` restriction, and a client redirect ending in `/device/callback` must not be treated as Dex's device callback | part of upstream commit `8e0b3e97` on `master` (dexidp/dex#5210), not released yet; drop with `feat(server): restrict grant types per client` on the upstream release carrying it |
| `fix(oidc): bound the fetch of the issuer's signing keys` | an issuer whose keys endpoint never answers makes every login and token exchange hang until Dex restarts | upstream commit `98972465` on `master` (dexidp/dex#5050), not released yet; drop on the upstream release carrying it |
| `fix(oidc): answer token exchange with 503 when the issuer's keys can't be fetched` | callers of token exchange (muster) can tell an outage from a bad token | upstream commit `95a78e33` on `master` (dexidp/dex#5055), not released yet; drop on the upstream release carrying it |
| `feat(server): put the connector ID in front of groups in issued tokens` | our identity providers and a customer's share one Dex, and `oidcGroupsPrefix: true` keeps their group names apart (`giantswarm-ad:<group>`, `customer:<group>`). dex-app turns it on. Our RBAC bindings and Kyverno policies use the prefixed names | fork-only. Upstream's `modifyGroupNames` prefix exists only for the `oidc` connector type, and our `microsoft` and `github` connectors can't use it |
| `feat(oauth2): implement Identity Assertion JWT (ID-JAG) issuance (DEP #4600) (#4611)` | muster obtains an ID-JAG for a backend's Resource Authorization Server, then redeems it there for that backend's access token (giantswarm/giantswarm#39102) | upstream commit `014575ce` on `master` (dexidp/dex#4611, merged 2026-11-11), not released yet. Our commit is a cherry-pick with three conflicts resolved for `v2.46.1`, so its patch differs from upstream's and the re-pin onto the first release carrying `014575ce` may stop on it: drop it there by hand |
| `fix(server): use invalid_request for an unsupported subject_token_type and reject any typ other than JWT (#5150)` | follow-up of the ID-JAG carry: an ID-JAG request answers with the right error, and a token typed for another purpose is not accepted as its subject | upstream commit `bde02ad6` on `master` (dexidp/dex#5150), not released yet; clean cherry-pick, drop on the upstream release carrying it |
| `feat(oauth2): carry auth_time from the subject token into the ID-JAG (#5180)` | follow-up of the ID-JAG carry: the authorization server redeeming the ID-JAG sees when the person signed in | upstream commit `24ae6cdc` on `master` (dexidp/dex#5180), not released yet; clean cherry-pick, drop on the upstream release carrying it |
| `feat(oauth2): let an ID-JAG policy set the client's ID at each audience (#5181)` | follow-up of the ID-JAG carry: the ID-JAG names muster by its client ID registered at each Resource Authorization Server (`idJAGPolicies.audienceClientIDs`) | upstream commit `0beb8a88` on `master` (dexidp/dex#5181), not released yet; clean cherry-pick, drop on the upstream release carrying it. Upstream commit `d6a63a00` (dexidp/dex#5319) then replaced `allowedAudiences`, `allowedScopes`, `audienceClientIDs` and `audienceClaims` with one `audiences` entry per audience. Dex ignores the old keys unless it is told to refuse unknown ones, so dex-app must render the new shape in the same release as that re-pin, or no client can get an ID-JAG |
| `fix(server): type access tokens at+jwt for clients with an ID-JAG policy (#5179)` | distinguishes newly issued access tokens from ID-JAG subjects; previously issued untyped access tokens require [staged activation](docs/id-jag.md#activating-a-policy-for-an-existing-client) until they expire | upstream commit `99754273` on `master` (dexidp/dex#5179), not released yet. Cherry-pick with three conflicts resolved for `v2.46.1` (our groups prefix kept next to it, tests from uncarried commits left out), so the re-pin may stop on it: drop it there by hand |
| `feat(oauth2): carry email_verified, and groups per audience, in ID-JAGs` | follow-up of the ID-JAG carry: a backend redeeming an ID-JAG must act at the Kubernetes API with the person's email and groups, which the ID-JAG did not carry (`idJAGPolicies.audienceClaims`, giantswarm/giantswarm#39102) | upstream commit `1d51ebf1` on `master` (dexidp/dex#5239), not released yet; clean cherry-pick, drop on the upstream release carrying it |
| `fix(oauth2): make connector_id optional for ID-JAG requests` | derives the connector from the verified subject ID token, reuses verification within the request, and retains client and connector restrictions (giantswarm/giantswarm#39102) | upstream commit `e08f1cfd` on `master` (dexidp/dex#5267), not released yet; adapted to the release line's existing token-exchange and audience-claim behavior; drop on the upstream release carrying it |
| `fix(oauth2): reject unsupported authorization details in ID-JAG requests` | rejects `authorization_details` with `invalid_authorization_details` instead of issuing a grant without evaluating the requested details | upstream commit `69b238a4` on `master` (dexidp/dex#5237), not released yet; cherry-pick with request and test identifiers adapted; drop on the upstream release carrying it |
| `test(saml): make certificate validation deterministic (#5260)` | validates SAML test signatures at a time within their fixture certificates' validity periods | upstream commit `f8e15be7` on `master` (dexidp/dex#5260), not released yet; uses the existing test certificate loader because this release's provider does not retain the certificate slice; drop on the upstream release carrying it |
| `feat(connector/oidc): optionally validate aud on ID token exchange` | an Agent's token is exchanged through an oidc connector that must accept only tokens addressed to it: without the check, an actor token minted for another audience, or a person's hub token passed through the remote agents connector, is exchanged as an Agent (giantswarm/giantswarm#36699) | dexidp/dex#5165, open (issue dexidp/dex#4397). Cherry-picks of `03e310eb` and `cfe2e8ab` (refuses `access_token` exchange while the check is on), each with a test-only conflict resolved (upstream's `TestTokenIdentityRootCAsWithOverride` context left out), so the re-pin may stop on them: drop it there by hand on the upstream release carrying it |
| `ci: update linter version` | upstream's `ci.yaml` installs the newest Go 1.27, and golangci-lint 2.13.1 can't read what Go 1.27.3 compiles, so its Lint job fails on our pull requests | upstream commit `0f16f5f4` on `master`, not released yet |
| `build(deps): bump golang.org/x/tools to v0.50.0` | the next commit applies only on top of this one | upstream commit `6a4849d2` on `master`, not released yet |
| `build(deps): bump golang.org/x/tools to v0.52.0` | with `x/tools` v0.49.0, `make generate-ent` can't read what Go 1.27.3 compiles, so the Test job of upstream's `ci.yaml` fails on our pull requests | upstream commit `12190976` on `master`, not released yet |
| `ci: bump helm/kind-action to v1.15.2` | `helm/kind-action` v1.15.0 can fail its checksum check of the kind binary, which fails the Test job of upstream's `ci.yaml` on our pull requests | upstream pins v1.15.2 on `master` since `1f0e6fad`, not released yet. Our commit is a one-line copy, not the upstream commit, which needs earlier upstream bumps. It ends up empty, and the re-pin drops it, once a release pins v1.15.2. If a release pins a newer version, name the commit in `ACCEPT_HUNKS` |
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
