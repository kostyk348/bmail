#!/bin/sh
# smoke.sh — offline checks of bmail (no network): CLI surface, auth-url construction, error paths.
#   BIN=./target/bmail scripts/smoke.sh
# Live calls (`bmail check`, `list`, `send`) need a valid refresh token; when Google answers
# invalid_grant the binary prints it — that is the real error, not a smoke failure.
set -eu

BIN="${BIN:-./target/bmail}"
case "$BIN" in /*) ;; *) BIN="$(pwd)/$BIN" ;; esac
TMP="${TMPDIR:-/tmp}/bmail-smoke.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }
[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build bmail.main -o target/bmail)"

echo "[1] version and help"
"$BIN" --version | grep -qx 'bmail 0.1.0' || fail "version"
"$BIN" help | grep -q 'bmail check' || fail "help"
"$BIN" help | grep -q 'bmail send' || fail "help send"

echo "[2] auth-url builds the Google consent URL from an env file"
printf 'GMAIL_CLIENT_ID=test-client-id\nGMAIL_CLIENT_SECRET="s3cr3t"\n' > "$TMP/.env"
URL=$("$BIN" auth-url --env "$TMP/.env") || fail "auth-url"
printf '%s' "$URL" | grep -q '^https://accounts.google.com/o/oauth2/v2/auth?client_id=test-client-id&' || fail "auth-url head: $URL"
printf '%s' "$URL" | grep -q 'redirect_uri=http%3A%2F%2F127.0.0.1%3A8765%2F' || fail "auth-url redirect"
printf '%s' "$URL" | grep -q 'scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fgmail.send' || fail "auth-url scope"
printf '%s' "$URL" | grep -q 'access_type=offline' || fail "auth-url offline"

echo "[3] error paths are explained"
RC=0
"$BIN" auth-url --env "$TMP/missing.env" > /dev/null 2> "$TMP/err" || RC=$?
[ "$RC" -eq 1 ] || fail "missing env exit $RC, want 1"
grep -q 'cannot read' "$TMP/err" || fail "missing env message: $(cat "$TMP/err")"
printf 'GMAIL_CLIENT_SECRET=only\n' > "$TMP/half.env"
RC=0
"$BIN" auth-url --env "$TMP/half.env" > /dev/null 2> "$TMP/err2" || RC=$?
[ "$RC" -eq 1 ] || fail "env without secret exit $RC, want 1"
grep -q 'GMAIL_CLIENT_ID missing' "$TMP/err2" || fail "auth-url env error: $(cat "$TMP/err2")"
printf '{"access_token":"a","refresh_token":"r","expires_in":1,"scope":"s","token_type":"Bearer"}\n' > "$TMP/token.json"
RC=0
"$BIN" check --env "$TMP/half.env" --token "$TMP/token.json" > /dev/null 2> "$TMP/err3" || RC=$?
[ "$RC" -eq 1 ] || fail "check without secret exit $RC, want 1"
grep -q 'GMAIL_CLIENT_ID / GMAIL_CLIENT_SECRET missing' "$TMP/err3" || fail "check env error: $(cat "$TMP/err3")"
RC=0
"$BIN" send --env "$TMP/.env" --token "$TMP/token.json" --to a@b.c > /dev/null 2> "$TMP/err4" || RC=$?
[ "$RC" -eq 1 ] || fail "send without subject exit $RC, want 1"
grep -q 'send needs --to and --subject' "$TMP/err4" || fail "send error: $(cat "$TMP/err4")"
RC=0
"$BIN" auth-code > /dev/null 2> "$TMP/err5" || RC=$?
[ "$RC" -eq 1 ] || fail "auth-code without code exit $RC, want 1"
grep -q 'auth-code needs the CODE' "$TMP/err5" || fail "auth-code error: $(cat "$TMP/err5")"
RC=0
"$BIN" frobnicate > /dev/null 2> "$TMP/err6" || RC=$?
[ "$RC" -eq 1 ] || fail "unknown command exit $RC, want 1"
grep -q "unknown command 'frobnicate'" "$TMP/err6" || fail "unknown command message: $(cat "$TMP/err6")"
RC=0
"$BIN" list --limit abc > /dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "--limit abc exit $RC, want 2"

echo "[4] MIME/encoding behaviour is covered by unit tests"
(cd "$(dirname "$0")/.." && blood test 2>&1 | tail -1 | grep -q 'failed=0') || fail "blood test failed"

echo "SMOKE OK (bmail: version/help, auth-url, env/token/send/auth-code errors, unit tests green)"
