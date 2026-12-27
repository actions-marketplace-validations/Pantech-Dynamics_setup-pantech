# Security policy

## Reporting a vulnerability

Please report security vulnerabilities privately by email to
[info@pantechdynamics.com](mailto:info@pantechdynamics.com). **Do not open a public GitHub
issue, discussion or pull request** for a suspected vulnerability.

Include the action version, the runner (`ubuntu-latest`, self-hosted...), what happened and how to
reproduce it. Never include real API keys or customer data. If a key may have been exposed, revoke
it in the Pantech console straight away.

We will acknowledge your report within three business days, keep you informed while we work on a
fix, and credit you in the release notes if you would like.

## What the action does with your key and the CLI

- The `api-key` input is masked (`::add-mask::`) before anything else runs, is never printed, and
  is refused if it contains whitespace or control characters, so it cannot add lines to
  `$GITHUB_ENV`. It is written only to `$GITHUB_ENV` as `PANTECH_API_KEY`.
- Inputs reach the scripts as environment variables, never as text pasted into a shell command, so
  an input cannot inject commands. The version is checked against `v<major>.<minor>.<patch>`.
- The CLI is downloaded only over HTTPS (TLS 1.2 or later, no redirects to anything else) from
  `https://pantechdynamics.com/cli`, and its archive is checked against that release's
  `SHA256SUMS` before it is unpacked, every time, including an archive restored from the cache.
  Only the `pantech` binary is unpacked, and it must be a regular file reporting the version asked for.
- No downloaded script is run. The only other action used, `actions/cache`, is pinned by commit SHA.

## Supported versions

Security fixes are released for the latest `v1` release; `@v1` always points at it.
