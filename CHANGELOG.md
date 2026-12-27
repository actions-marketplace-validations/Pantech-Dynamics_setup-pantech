# Changelog

What changed in each release of setup-pantech. Every pull request that changes behaviour adds a
line under **Unreleased**. Releasing renames that heading to the version and its date
(`## v1.1.0 — 2027-02-01`) before the tag is pushed.

## Unreleased

## v1.0.0 — 2026-12-27

### Added

- Installs the Pantech CLI (`version`: `latest` or a pinned version) on Linux and macOS runners,
  x86-64 and arm64, verified against the release's `SHA256SUMS` every time.
- Caches the archive with `actions/cache` (`cache`, default `true`).
- Sets `PANTECH_API_KEY` (and `PANTECH_NO_KEYRING=1`) for later steps from the `api-key` input,
  masked and never printed.
- Outputs `version`, `path` and `cache-hit`.
