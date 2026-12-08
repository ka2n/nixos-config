#!/bin/sh
# Run: sh home/dotfiles/local/bin/url-unwrap.test.sh
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat >"$work/wl-copy" <<'EOF'
#!/bin/sh
{ printf 'ARGS=%s\n' "$*"; cat; printf '\n--\n'; } >>"$WL_LOG"
EOF
chmod +x "$work/wl-copy"
export WL_LOG="$work/log"

sed \
  -e "s|@wl_copy@|$work/wl-copy|" \
  -e "s|@sed@|$(command -v sed)|" \
  -e "s|@head@|$(command -v head)|" \
  -e "s|@wc@|$(command -v wc)|" \
  -e "s|@cat@|$(command -v cat)|" \
  "$here/url-unwrap.sh" >"$work/url-unwrap"
script="$work/url-unwrap"

pass=0
fail=0
ok() { pass=$((pass + 1)); }
ng() { fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; }

check() {
  if "$@"; then ok; else ng "$name"; fi
}
log_empty() { [ ! -s "$WL_LOG" ]; }
log_is() { [ "$(cat "$WL_LOG")" = "$(printf '%b' "$1")" ]; }

expect_filter() {
  name=$1 input=$2 want=$3
  got=$(printf '%b' "$input" | sh "$script" --filter)
  rc=$?
  if [ "$rc" -eq 0 ] && [ "$got" = "$want" ]; then ok; else ng "$name (rc=$rc got=$got)"; fi
}

expect_noop() {
  name=$1 input=$2
  got=$(printf '%b' "$input" | sh "$script" --filter)
  rc=$?
  if [ "$rc" -eq 1 ] && [ -z "$got" ]; then ok; else ng "$name (rc=$rc got=$got)"; fi
}

# A non-final line only wraps at the right edge, so fixtures pad to a fixed width.
# shellcheck disable=SC2059
pad() { printf "%-${1}s" "$2"; }

a=$(pad 44 'https://example.com/very/long/pa')
expect_filter wrapped "$a\n  th?x=1&y=2" 'https://example.com/very/long/path?x=1&y=2'
expect_filter exactly-40-wide "$(pad 40 'https://example.com/a')\nbc" 'https://example.com/abc'
expect_filter box "│ $(pad 40 'https://example.com/a') │\n│ bc/def      │" 'https://example.com/abc/def'
expect_filter heavy-box "┏━━━━━━┓\n┃ $(pad 40 'https://example.com/a') ┃\n║ bc ║\n┗━━━━━━┛\n" 'https://example.com/abc'
expect_filter three-lines "$(pad 44 'http://example.com/a')\n$(pad 44 '  b')\n\tc\n" 'http://example.com/abc'
expect_filter four-lines-equal-middle "$(pad 44 'http://example.com/a')\n$(pad 42 b)\n$(pad 42 c)\nd" 'http://example.com/abcd'
expect_filter crlf "$(pad 44 'https://example.com/a')\r\nbc\r\n" 'https://example.com/abc'
expect_filter redirect "$(pad 44 'https://example.com/login?next=https://ex')\n  ample.com/x" \
  'https://example.com/login?next=https://example.com/x'
expect_filter edge-nbsp "$(pad 44 'https://example.com/a')\0302\0240\n  bc" 'https://example.com/abc'

expect_noop single-line 'https://example.com/abc'
expect_noop single-line-newline 'https://example.com/abc\n'
expect_noop single-line-bordered "┌────┐\n│ $(pad 44 'https://example.com/abc') │\n└────┘"
expect_noop prose 'see https://example.com/a\nbc for details'
expect_noop code 'if [ -f x ]; then\n  echo hi\nfi\n'
expect_noop non-url 'foo\nbar\n'
expect_noop empty ''
expect_noop ci-status 'https://ci.example/run/123\nFAILED\n'
expect_noop readme 'https://github.com/o/r\nREADME.md\n'
expect_noop blank-middle-short 'https://example.com/x\n\nfoo\n'
expect_noop border-middle-short 'https://example.com/x\n────────\nfoo\n'
expect_noop space-middle-short 'https://a.example/x\n   \nb\n'
expect_noop blank-middle "$a\n\nfoo\n"
expect_noop border-middle "$a\n────────\nfoo\n"
expect_noop space-middle "$a\n   \nb\n"
expect_noop first-39-wide "$(pad 39 'https://example.com/a')\nbc"
expect_noop second-url "$a\nhttps://b.example/y"
expect_noop uneven-middle "$(pad 44 'https://example.com/a')\n$(pad 44 b)\n$(pad 40 c)\nd"
expect_noop control-char "$a\n  a\0001b"
expect_noop nbsp-inside "$a\n  a\0302\0240b"
expect_noop ideographic-space-inside "$a\n  a\0343\0200\0200b"

long=$(printf 'a%.0s' $(seq 1 4100))
expect_noop too-long "https://example.com/\n$long"

for st in nil clear; do
  printf '%s\n  bc\n' "$a" | CLIPBOARD_STATE=$st sh "$script"
  name="$st state wrote" check log_empty
done

: >"$WL_LOG"
printf '%s\n  bc\n' "$a" | CLIPBOARD_STATE=sensitive sh "$script"
name='sensitive state wrote (wrapped)' check log_empty

want_url='https://example.com/very/long/pabc'
printf '%s\n  bc\n' "$a" | CLIPBOARD_STATE=data sh "$script"
name='watch write' check log_is "ARGS=--type text/plain;charset=utf-8\n$want_url\n--"

: >"$WL_LOG"
printf '%s\n  bc\n' "$a" | CLIPBOARD_STATE=data sh "$script" --primary
name='watch primary' check log_is "ARGS=--primary --type text/plain;charset=utf-8\n$want_url\n--"

: >"$WL_LOG"
printf 'https://example.com/abc' | CLIPBOARD_STATE=data sh "$script"
printf 'https://example.com/abc\n' | sh "$script" --primary
name='already joined: no rewrite' check log_empty

: >"$WL_LOG"
printf '%s\n%s\n' "$a" "$long" | CLIPBOARD_STATE=data sh "$script"
name='over-limit watch input: no write' check log_empty

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
