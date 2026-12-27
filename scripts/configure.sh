#!/usr/bin/env bash
# Makes the Pantech API key available to later steps of the job as PANTECH_API_KEY,
# without ever printing it.
#
# Environment (set by action.yml):
#   SETUP_PANTECH_API_KEY   the api-key input (empty: do nothing)
#   GITHUB_ENV              the file later steps' environment is read from

set -euo pipefail

fail() {
  printf '::error title=setup-pantech::%s\n' "$*" >&2
  exit 1
}

key="${SETUP_PANTECH_API_KEY:-}"
if [ -z "$key" ]; then
  printf 'No api-key given: PANTECH_API_KEY is left as it is.\n' >&2
  exit 0
fi

# Mask it first, so nothing below can print it, even by mistake. A mask covers one line, so a
# value pasted with line breaks has each of its lines masked before it is refused.
while IFS= read -r line; do
  if [ -n "$line" ]; then printf '::add-mask::%s\n' "$line"; fi
done <<<"$key"

# A key is one token. Refusing whitespace and control characters also stops a value from
# injecting extra lines into $GITHUB_ENV.
if [[ "$key" =~ [[:space:][:cntrl:]] ]]; then
  fail "api-key contains spaces, line breaks or control characters: check the secret's value"
fi
case "$key" in
  PAN_*) ;;
  *) fail "api-key does not look like a Pantech API key (they start with PAN_): check the secret's value" ;;
esac

: "${GITHUB_ENV:?GITHUB_ENV is not set: run this inside GitHub Actions}"
{
  printf 'PANTECH_API_KEY=%s\n' "$key"
  # CI runners have no keychain to use: read the key from the environment only.
  printf 'PANTECH_NO_KEYRING=1\n'
} >>"$GITHUB_ENV"
printf 'PANTECH_API_KEY is set for the rest of this job.\n' >&2
