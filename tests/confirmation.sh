#!/bin/sh
# Exercise the installer prompts without starting any installer action.
set -eu
d=$(mktemp -d /tmp/ss-confirm.XXXXXX)
trap 'rm -rf "$d"' EXIT
sed -n '/^RED=/,/^}$/p' setup-ssclash.sh > "$d/prompts"
. "$d/prompts"

check() {
  if printf '%b' "$1" | ask 'TEST' > "$d/out"; then result=yes; else result=no; fi
  if [ "$result" != "$2" ] || [ "$(grep -c 'TEST' "$d/out")" -ne "$3" ]; then
    cat "$d/out"
    exit 1
  fi
}
check 'y\n' yes 1
check 'Y\n' yes 1
check 'YeS\n' yes 1
check 'n\n' no 1
check 'NO\n' no 1
check '\n' no 1
check '' no 1
check 'x\n' no 2
check 'н\ny\n' yes 2
check 'yesplease\nn\n' no 2
check 'nope\n?\nY\n' yes 3
# A UTF-8 lead byte remains when Backspace erases only the last byte of н.
check '\0320y\ny\n' yes 2
check '\0320Y\n\n' no 2
echo PASS-confirmation
