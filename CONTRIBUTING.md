# Contributing to setup-pantech

Thanks for helping improve the Pantech CLI action. Report security issues privately as described
in [SECURITY.md](SECURITY.md), never in a public issue.

## Layout

```
action.yml            the composite action: inputs, outputs and its four steps
scripts/install.sh    resolve the version, download, verify SHA256SUMS, install, add to PATH
scripts/configure.sh  mask the API key and export it for later steps
tests/run.sh          tests for both scripts against a fake release served on 127.0.0.1
.github/workflows/    CI (lint, script tests, real installs on every runner type) and release
```

## Checks

You need bash, curl, python3 (for the test server) and shellcheck. Run these before opening a pull
request; CI runs them too, and also installs the real CLI with the action on Linux and macOS,
x86-64 and arm64.

```sh
shellcheck -x scripts/*.sh tests/run.sh
tests/run.sh
actionlint            # https://github.com/rhysd/actionlint
```

Rules for changes:

- Inputs reach scripts through `env:`, never `${{ }}` inside `run:` text.
- Pin every action by full commit SHA, with the version in a comment.
- Never print the key, and keep the checksum check on every path that installs a binary.
- Add a test to `tests/run.sh` for every behaviour, including the failure paths.

## Releasing

1. Move the **Unreleased** notes in `CHANGELOG.md` under a new heading, `## v1.2.3 — <date>`, and
   merge that to `main`.
2. Tag the merge commit and push the tag:

   ```sh
   git checkout main && git pull
   git tag -s v1.2.3 -m v1.2.3      # -s signs it; drop it if you have no signing key
   git push origin v1.2.3
   ```

3. The release workflow checks the changelog has that version, moves the major tag (`v1`) to it and
   publishes a GitHub release with that section as its notes.
4. The first time only: edit the release on GitHub, tick **Publish this Action to the GitHub
   Marketplace**, accept the Marketplace terms, choose the categories (Deployment, Utilities) and
   save. Later releases stay listed.

A breaking change (a removed input, a changed default) needs a new major version: tag `v2.0.0`,
and say in the README how to move from `v1`.

## Repository settings

- Protect `main` (required review and the CI checks) and protect tags matching `v*`, so only
  maintainers can move `v1`.
- Turn on immutable releases, Dependabot for `github-actions`, and secret scanning.
- `PANTECH_CI_READ_KEY` (optional): a read-only API key, for the CI job that checks `api-key`.
  It never runs for pull requests.
