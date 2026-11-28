# Release process

Releases are git tags, plus `.deb` files: the source DKMS package
(`sinput-dkms_<version>_all.deb`, from
[`scripts/build-source-deb.sh`](scripts/build-source-deb.sh)), the
kernel-independent support files both of the others depend on
(`sinput-common_<version>_all.deb`, from
[`scripts/build-common-deb.sh`](scripts/build-common-deb.sh)), and one
precompiled binary package per kernel
(`sinput-modules-<kernel-release>_<version>_<arch>.deb`). Each release
builds three kernels per target, picked when it's tagged (`first previous
latest`, see the build scripts' `--help`):

* **Raspberry Pi OS** (arm64, from
  [`scripts/build-rpi-debs.sh`](scripts/build-rpi-debs.sh), see
  [`docs/rpi-hil.md`](docs/rpi-hil.md)): the first kernel of the current
  series, the previous one and the latest, e.g. 6.18.29, 6.18.50, 6.18.60.
* **Ubuntu 26.04 and 24.04 LTS** (amd64, from
  [`scripts/build-ubuntu-debs.sh`](scripts/build-ubuntu-debs.sh), see
  [`docs/ubuntu.md`](docs/ubuntu.md)): for each, the kernel it shipped
  with, the previous one and the latest. GitHub and GitLab only. Their
  versions and file names end in the Ubuntu version, e.g.
  `sinput-modules-7.0.0-43-generic_0.4.4-ubuntu26.04_amd64.deb`, because
  24.04's HWE kernels can share a release name with 26.04's.

There is one `sinput-common` for all of them: it's `Architecture: all` and
the same on every target. More kernels can be added to a release later
(see "Extra kernels" below). How those files actually reach a
release differs by platform (see "What happens after the tag is pushed"
below) — GitHub and GitLab both automate it fully, while Gitea builds the
files but stops short of publishing them for a network reason specific to
that runner.

The one canonical version source is [`dkms.conf`](dkms.conf)'s
`PACKAGE_VERSION` — there's no second manifest file to keep in sync (unlike
some projects that track version in multiple places).

## Cutting a release

Decide the new version (semver: `MAJOR.MINOR.PATCH`, e.g. `0.1.0`), then run
[`scripts/release.sh`](scripts/release.sh):

```sh
scripts/release.sh 0.1.0
# or: RELEASE_VERSION=0.1.0 scripts/release.sh
```

It refuses to run on a dirty working tree, bumps `PACKAGE_VERSION` in
`dkms.conf` to match (or, if `dkms.conf` is already at that version — as it
was for the very first release — skips straight to tagging `HEAD` with no
bump commit), and creates annotated tag `v<version>` — all locally. Nothing
is pushed unless you pass `--push` (or run the `git push` commands it
prints at the end yourself); pass `--dry-run` first if you just want to see
what it would do.

Unlike a project with one canonical upstream remote, this repo's tag is
meant to land on every remote — `scripts/release.sh` pushes to every
configured git remote by default. Use `--remote NAME` (repeatable) or the
`RELEASE_REMOTES` environment variable (space-separated) to target specific
ones instead:

```sh
scripts/release.sh 0.1.0 --remote lnx-gitea --push
```

Note that `scripts/release.sh` only pushes `main` and the tag — if a remote
is otherwise behind (e.g. you've been pushing to one remote all along and
only just added another), push `main` there first so the tag lands on a
commit history that remote actually has.

### Prereleases

A version with a semver pre-release suffix, e.g. `0.1.0-rc0`
(`scripts/release.sh 0.1.0-rc0`), is tagged and built the same way, and the
GitHub release workflow detects the `-` suffix and marks the Release as a
prerelease. GitLab's Releases API has no equivalent prerelease flag, so its
release job creates a normal Release either way.

## What happens after the tag is pushed

Pushing the tag (alongside the branch, which `scripts/release.sh` also
pushes) triggers two things independently:

* The normal CI (`.gitea/workflows/ci.yml`, `.github/workflows/ci.yml`, and
  the `test`-stage jobs in `.gitlab-ci.yml`) runs on the branch push, same
  as any other commit to `main` — `checkpatch`, the kernel-build matrix, the
  real `dpkg -i`/`dpkg -r` dkms regression test, and so on.
* The tag push itself triggers `.gitea/workflows/release.yml`,
  `.github/workflows/release.yml`, and the `release` job in
  `.gitlab-ci.yml` (skipping that pipeline's own `test`-stage jobs — see
  the `.skip-on-tag` anchor there — since the branch push already ran
  them). All three verify `dkms.conf`'s `PACKAGE_VERSION` matches the tag
  (fails fast if a tag was created some other way) and build the `.deb`
  files listed at the top (Ubuntu ones on GitHub and GitLab only), then
  diverge:
  * **GitHub** generates release notes from `git log` since the previous
    tag, creates the Release via the REST API (using the auto-issued
    `GITHUB_TOKEN`, no secret to create), and uploads every `.deb` as an
    asset. A second job then builds and attaches the Ubuntu packages.
  * **GitLab** does the same via its own Releases API and Generic Package
    Registry, authenticating with the auto-issued `CI_JOB_TOKEN` (no secret
    to create there either) — the `.deb` files are uploaded to the Generic
    Package Registry first, then linked onto the Release as assets, since
    GitLab has no per-release upload URL the way GitHub's response does.
  * **Gitea** uploads all its `.deb` files plus the generated release notes as
    a plain downloadable workflow artifact instead of creating the Release
    automatically. This Gitea instance's job containers can reach the
    public internet (they install the Raspberry Pi apt archive over HTTPS
    a few steps earlier in the same job) but not `gitea.h.leenx.nz` itself
    — almost certainly because that hostname only resolves via internal
    LAN DNS that the job's container network doesn't have access to. That's
    a runner/container-network configuration question on the host running
    act_runner, not something fixable from workflow YAML alone. Until/unless
    that's addressed, creating the actual Gitea Release is a manual step:
    download the artifact from the workflow run, pick the release from the
    already-pushed tag in the Gitea web UI, paste in `release-notes.md`,
    and attach every `.deb` in the artifact.

These release jobs are deliberately **not** chained to the main CI workflow
(e.g. via `workflow_run`/`needs` across pipelines) — they don't re-verify
the dkms install/remove cycle themselves, they rely on the CI run triggered
by the same branch push to be the actual correctness gate. If you want to
be sure CI passed before trusting a release's assets, check the CI run for
that commit separately.

## Extra kernels on an existing release

When Raspberry Pi OS or Ubuntu ships a new kernel after a release, add a
`sinput-modules-<new-kernel>` package to that release rather than cutting a
new one. Releases from v0.4.1 on support this; earlier ones can't, because
their per-kernel packages each shipped `/etc/sinput/ids.conf` and so can't
be installed next to each other.

On GitHub this mostly happens by itself: the "New kernel .debs" workflow
([`.github/workflows/new-kernel-debs.yml`](.github/workflows/new-kernel-debs.yml))
runs every Monday and attaches packages for any `previous`/`latest`
Raspberry Pi and Ubuntu 26.04/24.04 kernel the newest release is missing.
The steps below are for anything else: an older release, another Ubuntu
release or architecture, or a specific kernel.

* **Raspberry Pi (GitHub)**: Actions → "Raspberry Pi targeted .debs" → Run workflow, with the
  release tag (e.g. `v0.4.1`) and the kernel release(s) (e.g. `6.18.60`, or
  `6.18.60+rpt-rpi-v8` as `uname -r` prints it; empty = current). It builds
  from the tag and attaches any package the release doesn't already have.
  Running it from here needs a token with admin rights on the repository
  (`gh workflow run` returns HTTP 403 otherwise); the web UI is fine.
* **Ubuntu (GitHub)**: Actions → "Ubuntu targeted .debs" → Run workflow,
  with the Ubuntu release, kernel release(s) (empty = that release's
  current kernel), `ref` set to the tag and `attach` on. Also the way to
  add Ubuntu releases a release doesn't build for (e.g. 26.10). See
  [`docs/ubuntu.md`](docs/ubuntu.md).

  Both GitHub workflows resolve the kernel list first and skip any kernel
  the release already has a `sinput-modules-*` package for, before
  building anything. If none is missing, the run ends green after about a
  minute, so `latest` is a cheap thing to run whenever you wonder whether
  a new kernel is out. The run summary lists what was skipped and what was
  built. Tick `force` to rebuild anyway; with `attach` on, that replaces
  the attached module packages (sinput-common is never replaced).
* **Raspberry Pi (Gitea / GitLab)**: run CI by hand on the tag with
  `kernel_releases` / `KERNEL_RELEASES` set, download the `rpi3-binary-deb`
  artifact, and attach the `sinput-modules-*.deb` to the release by hand.
  There's no equivalent for extra Ubuntu kernels on Gitea or GitLab (the
  GitLab `ubuntu-binary-debs` job only builds its fixed `first previous
  latest`): build them with the GitHub workflow above or locally, and
  attach them by hand.
* **Locally**: `scripts/build-rpi-debs.sh` in an arm64 `debian:trixie`
  container against a checkout of the tag (see
  [`docs/rpi-hil.md`](docs/rpi-hil.md)), or
  `scripts/podman-build-ubuntu-debs.sh` for Ubuntu (see
  [`docs/ubuntu.md`](docs/ubuntu.md)), then
  `gh release upload <tag> out/sinput-modules-*.deb`.

Where the kernel was built with debug info (Ubuntu's), each module
package comes with a `sinput-modules-<release>-dbgsym` package, built and
attached with it, from the first release after v0.4.4 on. Kernels added
to v0.4.4 or earlier, by the weekly workflow too, get none, even with
`force`: they're built with that tag's own `build-binary-deb.sh`, which
predates `-dbgsym` packages. The skip check only looks for the module
package, so if a run attaches the module but fails on its `-dbgsym`
package, re-run with `force`.

GitHub stores `+` in asset names as `.`, so
`sinput-modules-6.18.60+rpt-rpi-v8_0.4.1_arm64.deb` shows up as
`sinput-modules-6.18.60.rpt-rpi-v8_0.4.1_arm64.deb`; the package inside is
unchanged.

## Credentials needed

* **Gitea**: none currently, since release creation there is a manual step
  (see above). If the container network issue gets fixed and
  `.gitea/workflows/release.yml` goes back to calling the release/asset API
  directly, it would need a Gitea access token with repo read/write scope
  as a secret named `RELEASE_TOKEN` (the same PAT already used for
  `RENOVATE_TOKEN`, if one exists, would work fine there too).
* **GitHub**: nothing to create. `.github/workflows/release.yml` uses the
  `GITHUB_TOKEN` every workflow run gets automatically, scoped by the
  `permissions: contents: write` block in that file.
* **GitLab**: nothing to create either, as long as this project's CI/CD job
  token permissions are left at their default (unrestricted access to its
  own project's API). The `release` job in `.gitlab-ci.yml` uses the
  auto-issued `CI_JOB_TOKEN` against the Releases API and Generic Package
  Registry. If "Limit access to this project" job-token restrictions ever
  get enabled (Settings > CI/CD > Job token permissions), that job will
  start failing with 403/404s and would need an explicit allowlist entry
  for its own project, or a `RELEASE_TOKEN` PAT as a fallback.

## What went wrong on the first real release, and what's still unverified

Cutting `v0.1.0` took four attempts against real tag pushes to get past —
each round surfaced something neither `act` nor standalone request checks
had caught:

* **Gitea**: the container-network DNS issue described above. Fixed by
  switching that workflow to produce a downloadable artifact instead of
  calling the release API (see above) — not a real fix for the underlying
  network limitation, just a way to route around it.
* **GitHub, round 1**: raw `git` commands in the "Generate release notes"
  step failed with `fatal: detected dubious ownership in repository` — the
  checkout is owned by a different UID than the one running later `run:`
  steps in GitHub's hosted container setup. `act` doesn't reproduce this
  (its container UID handling differs from a real GitHub-hosted runner),
  so no amount of local dry-running caught it. Fixed by explicitly running
  `git config --global --add safe.directory "$GITHUB_WORKSPACE"` right
  after checkout.
* **GitHub, round 2**: with round 1 fixed, the create-release call
  succeeded, but parsing its response failed with `jq: parse error:
  Invalid string: control characters ... must be escaped`, which then
  cascaded into `curl: (3) URL rejected: No host part in the URL` on the
  asset-upload call (an empty `upload_url` from the failed parse). Root
  cause: `upload_url=$(echo "$response" | jq -r .upload_url | ...)` —
  this step's shell interprets backslash escapes in `echo`'s argument by
  default (dash-style, not bash's default of leaving them alone), which
  silently turns the literal `\n` sequences legitimately present inside
  the response body's JSON string back into raw newline bytes before jq
  ever sees them. Reproduced exactly (same error text) with a synthetic
  response locally, and confirmed `printf '%s' "$response" | jq ...`
  (which never reinterprets escapes, regardless of shell) fixes it.
  `$body`'s own construction earlier in the same step was never affected
  by this, since it's built via command substitution (`$(jq -Rs . < ...)`),
  which captures a command's stdout verbatim with no echo involved.
* **GitHub, round 3**: with round 2 fixed, the create-release call itself
  failed with `curl: (22) The requested URL returned error: 422` —
  because round 2's create-release call had actually succeeded (that
  attempt failed on parsing the response, not on creating the release),
  a real Release for `v0.1.0` already existed with 0 assets attached,
  and POSTing a second release with the same `tag_name` is a hard error
  on GitHub's side. Confirmed by fetching
  `GET /repos/{owner}/{repo}/releases/tags/v0.1.0` directly and finding
  the leftover release from round 2. Fixed by making the step
  idempotent: check for an existing release by tag first and reuse it
  (its `upload_url`) if found, only POST to create one otherwise. This
  isn't just a fix for this one debugging session -- any real run that
  fails between creating the release and finishing the asset uploads
  (a network blip, a GitHub outage) would hit the exact same 422 on
  retry without this.

All four fixes were re-verified before being committed. The idempotency
fix for round 3 got an unexpectedly strong local check: `act`'s GET
request against the real (unauthenticated-friendly, since the repo is
public) `releases/tags/v0.1.0` endpoint found and reused the actual
leftover release from round 2, confirming the logic against real GitHub
state rather than just a synthetic response. The round-1 (dubious
ownership) fix couldn't be verified this way -- `act` doesn't reproduce
GitHub-hosted runners' container UID handling at all, so that fix's real
confirmation was necessarily a live tag push.

`scripts/release.sh` itself was tested more thoroughly before ever running
for real, against a scratch clone: dry-run, a real bump/commit/tag,
multi-remote default behaviour, `--remote` filtering to a single remote,
`--push` against a local bare repo (confirming only the targeted remote
received anything), the "already at target version" first-release case,
and the error paths (dirty tree, already-existing tag, malformed version
string).
