# Releasing zsmtp

Prepare a signed commit on `sandbox`, qualify that same commit on `develop`,
and publish it with `just release`. GitHub creates the version tag when the
verified draft is published.

## Prepare and publish

Install Bash, Git, Just, jq, the Rust toolchain with Clippy and rustfmt, Cargo
Edit (`cargo set-version`), and the GitHub CLI. Authenticate `gh` for
`zsmtp/zsmtp` and configure a Git signing key that GitHub recognizes. Both
the fetch and push URLs for `origin` must identify that repository.

1. Commit your changes on `sandbox` using descriptive subjects. If the
   repository has a `CHANGELOG.md`, put pending release notes under
   `## Unreleased` as its first section. From the clean checkout, run a patch
   bump and push the resulting signed commit.

   ```sh
   git switch sandbox
   just bump && candidate=$(git rev-parse HEAD) && git push origin "$candidate:refs/heads/sandbox"
   ```

   Use `just bump-minor` or `just bump-major` for a minor or major release.
   The recipe runs `just test`, prepares the new version in a temporary Git
   worktree, checks it against the latest stable tag, and runs `cargo update`.
   When a tracked `CHANGELOG.md` exists, the bump dates the new version
   section in UTC, using a dependency update note if there are no pending
   entries. After a second successful `just test`, it signs the updated
   manifest, lockfile, and optional changelog in one commit and fast-forwards
   the working branch. The next version must be the immediate patch, minor,
   or major successor to the highest stable tag.

2. Wait for **CI OK** in **Test & Build** on the `sandbox` push. Fast-forward
   `develop` to that exact SHA. If resuming in another shell, set `candidate` to
   the full SHA from the successful run.

   ```sh
   git push origin "$candidate:refs/heads/develop"
   ```

3. Wait for **CI OK** on the `develop` push for that SHA. Run `just release`
   when ready to publish. The recipe captures the remote `develop` SHA, checks
   its CI gate, passes the SHA to the workflow, and watches the run ID GitHub
   returns. After success it rechecks the gate and fast-forwards `main`.
   Coverage reports independently.

The workflow builds archives for x86_64 and arm64 on Linux (musl) and macOS,
RPM and DEB packages for both Linux architectures, and the crate. It uses one
resolved Rust version. If `CHANGELOG.md` exists, the workflow requires a
nonempty entry for the release version and uses it as the release notes.
Otherwise it lists commit subjects since the previous stable tag, omitting
version bumps. Both paths link to the GitHub comparison when a previous
stable tag exists.
It verifies the file set, writes `SHA256SUMS`, attests the build, and checks
the draft asset digests before publishing. It then verifies the public tag and
downloads, and publishes or verifies the matching crate checksum on crates.io.
See the [release workflow](.github/workflows/release.yml).

## Recover a release

- **CI or the guard refused the SHA.** Inspect the indicated run. For a
  transient failure, rerun the failed jobs of that push. For a source fix,
  commit on `sandbox` and qualify the new SHA on both branches.
- **A release job failed.** If the SHA can still ship, rerun failed jobs on
  the original Release run. It can replace its own incomplete draft, verify
  an already published release, or finish registry publication. If a new run
  needs the same version, first confirm the original run has stopped and its
  draft is unpublished before removing the draft. A tagged version requires
  a fresh bump for any source fix.
- **The watcher stopped or the push to main failed.** Inspect the original
  Release run. After it succeeds, set `candidate` to its full SHA and
  `version` to its published version. Verify the tag and develop gate before
  retrying the fast-forward.

  ```sh
  test "$(gh api "repos/zsmtp/zsmtp/git/ref/tags/$version" --jq '.object.sha')" = "$candidate" &&
    bash .github/scripts/ci-ok-status.sh zsmtp/zsmtp "$candidate" &&
    git push origin "$candidate:refs/heads/main"
  ```

## Verify a download

Download the asset and `SHA256SUMS` from the same release. In their directory,
set `asset` to the downloaded filename and run both checks.

```sh
sha256sum --check --ignore-missing SHA256SUMS
gh attestation verify "$asset" --repo zsmtp/zsmtp \
  --signer-workflow zsmtp/zsmtp/.github/workflows/release.yml
```

## Repository setup

Use `main` as the default branch. Require signed commits and linear history on
`main` and `develop`, require **CI OK** on `main`, and allow the operator to
fast-forward both branches. Disable force pushes and deletions. Protect stable
version tags from updates and deletion and allow the Release workflow to
create them. Enable immutable releases where available. Configure crates.io
Trusted Publishing for `zsmtp/zsmtp` and `release.yml`, and allow `develop`
in any release environment.

For the initial rollout, put the workflow with its `expected_sha` dispatch
input on the default branch. Qualify the first bumped candidate containing
the workflow on `sandbox` and `develop`, then fast-forward `main` to that
green SHA before the first dispatch. Subsequent promotions to `main` happen
after publication.

`just hooks` enables an optional local check that a push to `develop` carries
a version above the latest local stable tag.
