#!/bin/sh
# Command paths (replaced by Nix)
wl_copy=@wl_copy@
sed=@sed@
head=@head@
wc=@wc@
cat=@cat@

# Handler for wl-paste --watch: re-join a URL that a TUI hard-wrapped.
# Usage: url-unwrap [--primary | --filter]
# --filter exists so tests can exercise the rule without Wayland.

# Byte semantics for the length check, sed and the glob patterns below.
export LC_ALL=C

max_bytes=4096
# Each line costs a few forks; a wrapped URL of max_bytes at 40 columns is ~100 lines.
max_lines=128
min_wrap_width=40

box=$(printf '\342[\224\225][\200-\277]')
nbsp=$(printf '\302\240')
ideographic_space=$(printf '\343\200\200')
cr=$(printf '\r')
edge="([[:space:]]|$box|$nbsp|$ideographic_space)"

trim() {
  printf '%s\n' "$1" | $sed -E -e "s/^$edge+//" -e "s/$edge+\$//"
}

# Raw width in characters: a URL only wraps when it reaches the terminal's right edge.
width() {
  printf '%s' "$1" | LC_ALL=C.UTF-8 $wc -m
}

# Prints the joined URL, or nothing and returns 1 when the rule does not apply.
# Deliberately strict: anything that is not purely a hard-wrapped URL is left alone.
unwrap() {
  joined=
  count=0
  lines=0
  gap=0
  prev_w=0
  mid_w=0
  while IFS= read -r raw; do
    lines=$((lines + 1))
    [ "$lines" -le "$max_lines" ] || return 1
    raw=${raw%"$cr"}
    line=$(trim "$raw")
    if [ -z "$line" ]; then
      [ "$count" -gt 0 ] && gap=1
      continue
    fi
    [ "$gap" -eq 0 ] || return 1
    count=$((count + 1))
    case $line in
      http://* | https://*)
        [ "$count" -eq 1 ] || return 1
        ;;
      *)
        [ "$count" -gt 1 ] || return 1
        ;;
    esac
    if [ "$count" -ge 2 ]; then
      [ "$prev_w" -ge "$min_wrap_width" ] || return 1
    fi
    if [ "$count" -eq 3 ]; then
      mid_w=$prev_w
    elif [ "$count" -gt 3 ]; then
      [ "$prev_w" -eq "$mid_w" ] || return 1
    fi
    prev_w=$(width "$raw")
    joined=$joined$line
  done <<EOF
$1
EOF

  [ "$count" -ge 2 ] || return 1
  case $joined in
    *"$nbsp"* | *"$ideographic_space"*) return 1 ;;
  esac
  printf '%s\n' "$joined" |
    $sed -E -n '/^https?:\/\/[^[:space:][:cntrl:]]+$/!q1' || return 1
  printf '%s' "$joined"
}

mode=watch
copy_args=
case ${1:-} in
  --filter) mode=filter ;;
  --primary) copy_args=--primary ;;
esac

bail() {
  [ "$mode" = filter ] && exit 1
  exit 0
}

if [ "$mode" = watch ] && [ -n "${CLIPBOARD_STATE:-}" ] && [ "$CLIPBOARD_STATE" != data ]; then
  exit 0
fi

# The sentinel keeps command substitution from eating trailing newlines.
input=$($head -c $((max_bytes + 1)); printf x)
input=${input%x}
if [ "${#input}" -gt "$max_bytes" ]; then
  $cat >/dev/null
  bail
fi

case $input in
  *"
"*) ;;
  *) bail ;;
esac
case $input in
  *http://* | *https://*) ;;
  *) bail ;;
esac

while :; do
  case $input in
    *"
") input=${input%?} ;;
    *) break ;;
  esac
done

result=$(unwrap "$input") || bail
if [ "$mode" = filter ]; then
  printf '%s\n' "$result"
  exit 0
fi
# Writing re-triggers the watcher; the joined text has no newline, so it is a no-op there.
printf '%s' "$result" | $wl_copy $copy_args --type 'text/plain;charset=utf-8'
