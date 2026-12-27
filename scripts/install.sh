#!/usr/bin/env bash
# Installs the Pantech CLI for setup-pantech.
#
#   install.sh resolve   find the version and paths, write them to $GITHUB_OUTPUT
#   install.sh install   download (or reuse a cached archive), verify, install, add to $GITHUB_PATH
#
# It uses the same release files as https://pantechdynamics.com/install:
#   <base>/latest.txt                              the newest version
#   <base>/<version>/pantech_<os>_<arch>.tar.gz    the build
#   <base>/<version>/SHA256SUMS                    its checksum
# but never runs a downloaded script. Every archive, downloaded or restored from the cache, is
# checked against a freshly downloaded SHA256SUMS before it is unpacked.
#
# Environment (set by action.yml):
#   SETUP_PANTECH_VERSION   "latest" (default), "v0.20.0" or "0.20.0"
#   RUNNER_TOOL_CACHE, RUNNER_TEMP, GITHUB_OUTPUT, GITHUB_PATH
# Tests may pass --download-url <url> as the first arguments; the action never does.

set -euo pipefail

DOWNLOAD_URL="https://pantechdynamics.com/cli"
VERSION_RE='^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'

fail() {
  printf '::error title=setup-pantech::%s\n' "$*" >&2
  exit 1
}

note() { printf '%s\n' "$*" >&2; }

if [ "${1:-}" = "--download-url" ]; then
  DOWNLOAD_URL="${2:?--download-url needs a value}"
  shift 2
  case "$DOWNLOAD_URL" in
    https://*) ;;
    http://127.0.0.1:* | http://localhost:*) ;;
    *) fail "--download-url must be https://" ;;
  esac
fi

: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set: run this inside GitHub Actions}"

platform() {
  local os arch
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    *) fail "the Pantech CLI runs on Linux and macOS runners, not $(uname -s); use runs-on: ubuntu-latest or macos-latest" ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=amd64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *) fail "no Pantech CLI build for $(uname -m)" ;;
  esac
  printf '%s_%s' "$os" "$arch"
}

download() {
  # download <url> <file>
  case "$1" in
    http://127.0.0.1:* | http://localhost:*)
      # Only reachable through --download-url, for tests against a server on this machine.
      curl --fail --silent --show-error --max-time 60 --output "$2" "$1"
      ;;
    *)
      # HTTPS only, TLS 1.2 or later, never redirected to anything but HTTPS, bounded time.
      curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
        --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 300 --output "$2" "$1"
      ;;
  esac
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

normalize_version() {
  local v
  v=$(printf '%s' "$1" | tr -d '[:space:]')
  case "$v" in v*) ;; *) v="v$v" ;; esac
  printf '%s' "$v"
}

resolve() {
  local requested version plat tmp dir
  requested="${SETUP_PANTECH_VERSION:-latest}"
  requested=$(printf '%s' "$requested" | tr -d '[:space:]')
  plat=$(platform)
  if [ -z "$requested" ] || [ "$requested" = latest ]; then
    tmp=$(mktemp)
    download "$DOWNLOAD_URL/latest.txt" "$tmp" || fail "could not find the latest Pantech CLI version"
    version=$(normalize_version "$(head -c 64 "$tmp")")
    rm -f "$tmp"
  else
    version=$(normalize_version "$requested")
  fi
  [[ "$version" =~ $VERSION_RE ]] || fail "\"$requested\" is not a version: use latest, or one like v0.20.0"

  dir="${RUNNER_TOOL_CACHE:-${RUNNER_TEMP:-/tmp}}/pantech/${version#v}/${plat}"
  {
    printf 'version=%s\n' "$version"
    printf 'platform=%s\n' "$plat"
    printf 'dir=%s\n' "$dir"
    printf 'archive=%s\n' "$dir/pantech_${plat}.tar.gz"
  } >>"$GITHUB_OUTPUT"
  note "Pantech CLI $version for $plat"
}

install_cli() {
  local version plat dir archive name tmp want got bin reported
  version=$(normalize_version "${SETUP_PANTECH_RESOLVED_VERSION:?}")
  [[ "$version" =~ $VERSION_RE ]] || fail "bad resolved version"
  plat=$(platform)
  dir="${SETUP_PANTECH_DIR:?}"
  name="pantech_${plat}.tar.gz"
  archive="$dir/$name"
  mkdir -p "$dir/bin"

  tmp=$(mktemp -d)
  # shellcheck disable=SC2064 # expand now: tmp is local
  trap "rm -rf '$tmp'" EXIT

  download "$DOWNLOAD_URL/$version/SHA256SUMS" "$tmp/SHA256SUMS" || fail "no SHA256SUMS for $version"
  want=$(awk -v f="$name" '$2 == f || $2 == "*"f {print $1}' "$tmp/SHA256SUMS" | head -n 1)
  [[ "$want" =~ ^[0-9a-f]{64}$ ]] || fail "SHA256SUMS for $version does not list $name"

  local cache_hit=false
  if [ -f "$archive" ] && [ "$(sha256 "$archive")" = "$want" ]; then
    cache_hit=true
    note "Using the cached archive, checksum verified"
  else
    download "$DOWNLOAD_URL/$version/$name" "$tmp/$name" || fail "no $name for $version"
    got=$(sha256 "$tmp/$name")
    [ "$got" = "$want" ] || fail "the download does not match its SHA256SUMS checksum: not installing it"
    mv -f "$tmp/$name" "$archive"
    note "Downloaded $name, checksum verified"
  fi

  # Unpack only the binary, into a fresh directory.
  rm -rf "$tmp/x" && mkdir -p "$tmp/x"
  tar -xzf "$archive" -C "$tmp/x" pantech || fail "$name does not contain the pantech binary"
  [ -f "$tmp/x/pantech" ] && [ ! -L "$tmp/x/pantech" ] || fail "$name holds no regular pantech binary"
  bin="$dir/bin/pantech"
  install -m 0755 "$tmp/x/pantech" "$bin"

  reported=$("$bin" --version 2>/dev/null | head -n 1) || fail "the installed pantech binary does not run"
  case "$reported" in
    *"$version"*) ;;
    *) fail "pantech --version says \"$reported\", expected $version" ;;
  esac

  printf '%s\n' "$dir/bin" >>"${GITHUB_PATH:?}"
  {
    printf 'path=%s\n' "$bin"
    printf 'cache-hit=%s\n' "$cache_hit"
  } >>"$GITHUB_OUTPUT"
  note "Installed $reported to $bin"
}

case "${1:-}" in
  resolve) resolve ;;
  install) install_cli ;;
  *) fail "usage: install.sh [--download-url URL] resolve|install" ;;
esac
