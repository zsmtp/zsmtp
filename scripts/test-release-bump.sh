#!/usr/bin/env bash
# Exercise bump failure recovery with disposable fixtures.
set -euo pipefail
root=$(git rev-parse --show-toplevel)
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
for phase in baseline candidate; do
    repo="$temp/$phase"
    git init -q -b sandbox "$repo"
    cd "$repo"
    mkdir -p src .justfiles bin
    cp "$root/.justfiles/release.just" .justfiles/
    cat > Cargo.toml <<'TOML'
[package]
name = "bump-fixture"
version = "0.1.0"
edition = "2024"
TOML
    touch src/lib.rs
    cargo generate-lockfile --offline
    cat > .justfile <<'JUST'
import '.justfiles/release.just'
test:
    #!/bin/bash
    set -eu
    if [[ "$PHASE" == baseline || -f "$EDITOR_REPO/../tested-$PHASE" ]]; then
        echo staged >> "$EDITOR_REPO/src/lib.rs"
        git -C "$EDITOR_REPO" add src/lib.rs
        echo unstaged >> "$EDITOR_REPO/src/lib.rs"
        exit 1
    fi
    touch "$EDITOR_REPO/../tested-$PHASE"
JUST
    cat > bin/cargo-set-version <<'STUB'
#!/bin/sh
sed 's/version = "0.1.0"/version = "0.1.1"/' Cargo.toml > manifest.tmp
mv manifest.tmp Cargo.toml
STUB
    # External watchers and branch overrides belong to the caller, not this fixture.
    printf '#!/bin/sh\nexit 1\n' > bin/pgrep
    chmod +x bin/cargo-set-version bin/pgrep
    git add .
    git -c user.name=Test -c user.email=test@example.org commit -qm initial --no-gpg-sign
    git remote add origin "$repo"
    log="$temp/$phase.log"
    if RELEASE_BUMP_BRANCH=sandbox PHASE=$phase EDITOR_REPO=$repo PATH="$repo/bin:$PATH" just bump >"$log" 2>&1; then
        cat "$log" >&2
        echo "Expected the $phase test gate to reject the bump" >&2
        exit 1
    fi
    if [[ "$(git show :src/lib.rs)" != staged || "$(cat src/lib.rs)" != $'staged\nunstaged' ]] ||
        ! git diff --exit-code HEAD -- Cargo.toml Cargo.lock; then
        cat "$log" >&2
        echo "The failed $phase test gate did not preserve the expected files" >&2
        exit 1
    fi
    echo "Passed: failed $phase gate preserved the staged and unstaged changes"
done

# An existing changelog supplies the notes for this version, including on retry.
mkdir "$temp/notes"
cd "$temp/notes"
cat > CHANGELOG.md <<'NOTES'
# Changelog

## Unreleased

- Preserve this release note.

## [0.1.0] - 2026-01-01

- Previous release.
NOTES
changelog() { bash "$root/.github/scripts/changelog.sh" "$@"; }
changelog release 0.1.1
grep -Fxq "## [0.1.1] - $(date -u +%F)" CHANGELOG.md
[[ "$(changelog notes 0.1.1)" == "- Preserve this release note." ]]
[[ "$(changelog notes 0.1.0)" == "- Previous release." ]]
cp CHANGELOG.md expected
if changelog release 0.1.1 2>/dev/null || changelog notes 0.1.2 2>/dev/null; then exit 1; fi
cmp expected CHANGELOG.md
echo "Passed: changelog rotation, note selection, and duplicate version rejection"
