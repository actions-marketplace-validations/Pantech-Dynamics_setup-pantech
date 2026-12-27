#!/usr/bin/env bash
# Tests for scripts/install.sh and scripts/configure.sh, run locally or in CI:
#
#   tests/run.sh
#
# Serves a fake release (latest.txt, archives, SHA256SUMS) from 127.0.0.1, fakes the GitHub
# Actions files ($GITHUB_OUTPUT, $GITHUB_PATH, $GITHUB_ENV) and, through a fake `uname` on
# PATH, the runner's OS and CPU. Nothing reaches the internet.

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
INSTALL="$ROOT/scripts/install.sh"
CONFIGURE="$ROOT/scripts/configure.sh"
WORK=$(mktemp -d)
SERVER_PID=""
PASSED=0
FAILED=0

cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

real_uname=$(command -v uname)
REAL_OS=$("$real_uname" -s)
case "$REAL_OS" in Linux) OS=linux ;; Darwin) OS=darwin ;; *) echo "run the tests on Linux or macOS" >&2; exit 1 ;; esac
case "$("$real_uname" -m)" in x86_64 | amd64) ARCH=amd64 ;; *) ARCH=arm64 ;; esac
PLAT="${OS}_${ARCH}"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# -- a fake uname, so tests can pretend to be another OS or CPU -------------------------
mkdir -p "$WORK/fakebin"
cat >"$WORK/fakebin/uname" <<EOF
#!/usr/bin/env bash
case "\${1:-}" in
  -s) if [ -n "\${FAKE_UNAME_S:-}" ]; then echo "\$FAKE_UNAME_S"; else "$real_uname" -s; fi ;;
  -m) if [ -n "\${FAKE_UNAME_M:-}" ]; then echo "\$FAKE_UNAME_M"; else "$real_uname" -m; fi ;;
  *) "$real_uname" "\$@" ;;
esac
EOF
chmod +x "$WORK/fakebin/uname"
export PATH="$WORK/fakebin:$PATH"

# -- a fake release ------------------------------------------------------------------------
make_build() { # make_build <version> <platform> [reported version]
  local version=$1 plat=$2 reported=${3:-$1} dir
  dir="$WORK/www/$version"
  mkdir -p "$dir" "$WORK/build"
  printf '#!/bin/sh\necho "pantech %s"\n' "$reported" >"$WORK/build/pantech"
  chmod +x "$WORK/build/pantech"
  tar -czf "$dir/pantech_${plat}.tar.gz" -C "$WORK/build" pantech
  (cd "$dir" && for f in pantech_*.tar.gz; do printf '%s  %s\n' "$(sha256 "$f")" "$f"; done >SHA256SUMS)
}

mkdir -p "$WORK/www"
echo "v9.9.9" >"$WORK/www/latest.txt"
make_build v9.9.9 "$PLAT"
make_build v9.9.9 linux_arm64
make_build v1.0.0 "$PLAT" v0.0.1 # reports the wrong version

PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
(cd "$WORK/www" && exec python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) &
SERVER_PID=$!
URL="http://127.0.0.1:$PORT"
for _ in $(seq 1 50); do curl -fs "$URL/latest.txt" >/dev/null 2>&1 && break; sleep 0.1; done

# -- helpers -----------------------------------------------------------------------------
fresh_env() {
  export RUNNER_TOOL_CACHE="$WORK/toolcache-$RANDOM"
  export GITHUB_OUTPUT="$WORK/out-$RANDOM" GITHUB_PATH="$WORK/path-$RANDOM" GITHUB_ENV="$WORK/env-$RANDOM"
  : >"$GITHUB_OUTPUT"; : >"$GITHUB_PATH"; : >"$GITHUB_ENV"
  unset SETUP_PANTECH_VERSION SETUP_PANTECH_API_KEY FAKE_UNAME_S FAKE_UNAME_M || true
}

output() { grep "^$1=" "$GITHUB_OUTPUT" | tail -n 1 | cut -d= -f2-; }

ok() { PASSED=$((PASSED + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAILED=$((FAILED + 1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '     %s\n' "$2"; return 0; }

resolve_and_install() {
  "$INSTALL" --download-url "$URL" resolve 2>"$WORK/err" || return 1
  SETUP_PANTECH_RESOLVED_VERSION=$(output version) SETUP_PANTECH_DIR=$(output dir) \
    "$INSTALL" --download-url "$URL" install 2>>"$WORK/err"
}

# -- install.sh ------------------------------------------------------------------------------
fresh_env
if "$INSTALL" --download-url "$URL" resolve 2>/dev/null && [ "$(output version)" = v9.9.9 ] &&
  [ "$(output platform)" = "$PLAT" ] && [ "$(output dir)" = "$RUNNER_TOOL_CACHE/pantech/9.9.9/$PLAT" ]; then
  ok "resolve: latest reads latest.txt"
else bad "resolve: latest reads latest.txt" "$(cat "$GITHUB_OUTPUT")"; fi

fresh_env
if SETUP_PANTECH_VERSION=" 9.9.9 " "$INSTALL" --download-url "$URL" resolve 2>/dev/null &&
  [ "$(output version)" = v9.9.9 ]; then ok "resolve: 9.9.9 becomes v9.9.9"
else bad "resolve: 9.9.9 becomes v9.9.9"; fi

# shellcheck disable=SC2016 # the $(id) is meant literally
for v in '9.9' 'v1.2.3; rm -rf /' '$(id)' '../../etc' 'v1.2.3
v2'; do
  fresh_env
  if SETUP_PANTECH_VERSION="$v" "$INSTALL" --download-url "$URL" resolve 2>"$WORK/err"; then
    bad "resolve: rejects version [$v]"
  elif grep -q "is not a version" "$WORK/err" && [ ! -s "$GITHUB_OUTPUT" ]; then
    ok "resolve: rejects version [$(printf '%s' "$v" | tr '\n' ' ')]"
  else bad "resolve: rejects version [$v]" "$(cat "$WORK/err")"; fi
done

fresh_env
echo 'not-a-version; echo pwned' >"$WORK/www/latest.txt"
if "$INSTALL" --download-url "$URL" resolve 2>/dev/null; then bad "resolve: rejects a bad latest.txt"
else ok "resolve: rejects a bad latest.txt"; fi
echo "v9.9.9" >"$WORK/www/latest.txt"

fresh_env
if resolve_and_install && [ "$(output cache-hit)" = false ] && [ -x "$(output path)" ] &&
  grep -qx "$RUNNER_TOOL_CACHE/pantech/9.9.9/$PLAT/bin" "$GITHUB_PATH" &&
  [ "$("$(output path)" --version)" = "pantech v9.9.9" ]; then
  ok "install: downloads, verifies and installs"
else bad "install: downloads, verifies and installs" "$(cat "$WORK/err")"; fi

# Same tool cache: the archive is reused after its checksum is checked again.
: >"$GITHUB_OUTPUT"
if resolve_and_install && [ "$(output cache-hit)" = true ]; then ok "install: reuses a verified cached archive"
else bad "install: reuses a verified cached archive" "$(cat "$WORK/err")"; fi

# A tampered cached archive is thrown away and downloaded again.
echo "tampered" >>"$RUNNER_TOOL_CACHE/pantech/9.9.9/$PLAT/pantech_${PLAT}.tar.gz"
: >"$GITHUB_OUTPUT"
if resolve_and_install && [ "$(output cache-hit)" = false ] &&
  [ "$("$(output path)" --version)" = "pantech v9.9.9" ]; then
  ok "install: replaces a tampered cached archive"
else bad "install: replaces a tampered cached archive" "$(cat "$WORK/err")"; fi

# A download that does not match SHA256SUMS is never installed.
fresh_env
cp "$WORK/www/v9.9.9/pantech_${PLAT}.tar.gz" "$WORK/good.tgz"
printf 'evil' >>"$WORK/www/v9.9.9/pantech_${PLAT}.tar.gz"
if resolve_and_install; then bad "install: refuses a download with the wrong checksum"
elif grep -q "does not match its SHA256SUMS checksum" "$WORK/err" && [ ! -e "$(output dir)/bin/pantech" ] &&
  [ ! -s "$GITHUB_PATH" ]; then
  ok "install: refuses a download with the wrong checksum"
else bad "install: refuses a download with the wrong checksum" "$(cat "$WORK/err")"; fi
cp "$WORK/good.tgz" "$WORK/www/v9.9.9/pantech_${PLAT}.tar.gz"

fresh_env
cp "$WORK/www/v9.9.9/SHA256SUMS" "$WORK/sums"
grep -v "pantech_${PLAT}" "$WORK/sums" >"$WORK/www/v9.9.9/SHA256SUMS" || true
if resolve_and_install; then bad "install: refuses when SHA256SUMS lacks the build"
elif grep -q "does not list" "$WORK/err"; then ok "install: refuses when SHA256SUMS lacks the build"
else bad "install: refuses when SHA256SUMS lacks the build" "$(cat "$WORK/err")"; fi
cp "$WORK/sums" "$WORK/www/v9.9.9/SHA256SUMS"

fresh_env
if SETUP_PANTECH_VERSION=v1.0.0 resolve_and_install; then bad "install: refuses a binary reporting another version"
elif grep -q "expected v1.0.0" "$WORK/err"; then ok "install: refuses a binary reporting another version"
else bad "install: refuses a binary reporting another version" "$(cat "$WORK/err")"; fi

fresh_env
if SETUP_PANTECH_VERSION=v4.0.4 resolve_and_install; then bad "install: a missing version fails"
elif grep -q "no SHA256SUMS for v4.0.4" "$WORK/err"; then ok "install: a missing version fails"
else bad "install: a missing version fails" "$(cat "$WORK/err")"; fi

# An archive whose pantech is a symlink is refused.
fresh_env
mkdir -p "$WORK/www/v7.7.7" "$WORK/sym"
ln -sf /bin/sh "$WORK/sym/pantech"
tar -czf "$WORK/www/v7.7.7/pantech_${PLAT}.tar.gz" -C "$WORK/sym" pantech
(cd "$WORK/www/v7.7.7" && printf '%s  %s\n' "$(sha256 "pantech_${PLAT}.tar.gz")" "pantech_${PLAT}.tar.gz" >SHA256SUMS)
if SETUP_PANTECH_VERSION=v7.7.7 resolve_and_install; then bad "install: refuses a symlinked binary"
elif grep -q "no regular pantech binary" "$WORK/err"; then ok "install: refuses a symlinked binary"
else bad "install: refuses a symlinked binary" "$(cat "$WORK/err")"; fi

fresh_env
if FAKE_UNAME_S=Linux FAKE_UNAME_M=aarch64 "$INSTALL" --download-url "$URL" resolve 2>/dev/null &&
  [ "$(output platform)" = linux_arm64 ]; then ok "resolve: aarch64 is linux_arm64"
else bad "resolve: aarch64 is linux_arm64"; fi

fresh_env
if FAKE_UNAME_S=MINGW64_NT-10.0 "$INSTALL" --download-url "$URL" resolve 2>"$WORK/err"; then bad "resolve: Windows is refused"
elif grep -q "Linux and macOS runners" "$WORK/err"; then ok "resolve: Windows is refused"
else bad "resolve: Windows is refused" "$(cat "$WORK/err")"; fi

fresh_env
if FAKE_UNAME_M=s390x "$INSTALL" --download-url "$URL" resolve 2>/dev/null; then bad "resolve: unknown CPU is refused"
else ok "resolve: unknown CPU is refused"; fi

fresh_env
for u in "http://evil.example/cli" "ftp://x" "file:///etc"; do
  if "$INSTALL" --download-url "$u" resolve 2>/dev/null; then bad "install: refuses download URL $u"
  else ok "install: refuses download URL $u"; fi
done

# -- configure.sh ----------------------------------------------------------------------------
KEY="PAN_test_secret_0123456789"

fresh_env
if SETUP_PANTECH_API_KEY="" "$CONFIGURE" >"$WORK/stdout" 2>"$WORK/err" && [ ! -s "$GITHUB_ENV" ]; then
  ok "configure: no key, nothing set"
else bad "configure: no key, nothing set"; fi

fresh_env
if SETUP_PANTECH_API_KEY="$KEY" "$CONFIGURE" >"$WORK/stdout" 2>"$WORK/err" &&
  [ "$(cat "$WORK/stdout")" = "::add-mask::$KEY" ] && ! grep -q "$KEY" "$WORK/err" &&
  grep -qx "PANTECH_API_KEY=$KEY" "$GITHUB_ENV" && grep -qx "PANTECH_NO_KEYRING=1" "$GITHUB_ENV" &&
  [ "$(wc -l <"$GITHUB_ENV" | tr -d ' ')" = 2 ]; then
  ok "configure: masks the key, then exports it"
else bad "configure: masks the key, then exports it" "$(cat "$WORK/stdout" "$WORK/err")"; fi

for k in "PAN_a
EVIL=1" "PAN_a b" "PAN_a	b" "not-a-pantech-key"; do
  fresh_env
  if SETUP_PANTECH_API_KEY="$k" "$CONFIGURE" >"$WORK/stdout" 2>"$WORK/err"; then
    bad "configure: refuses key [$(printf '%s' "$k" | tr '\n\t' '  ')]"
  elif [ ! -s "$GITHUB_ENV" ] && grep -q "::add-mask::" "$WORK/stdout"; then
    ok "configure: refuses key [$(printf '%s' "$k" | tr '\n\t' '  ')], masked first"
  else bad "configure: refuses key [$k]" "$(cat "$WORK/stdout" "$WORK/err")"; fi
done

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
