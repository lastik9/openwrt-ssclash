#!/bin/sh
set -eu
d=$(mktemp -d /tmp/ss-storage.XXXXXX)
trap 'rm -rf "$d"' EXIT
sed -n '/^persist_storage() (/,/^)/p' setup-ssclash.sh | sed "s|/tmp/clash/|$d/ram/|g" > "$d/lib"
. "$d/lib"
msg() { echo "$1"; }
die() { echo "$1"; exit 1; }
CLASH_DIR="$d/root"
mkdir "$CLASH_DIR"
cd "$CLASH_DIR"
persist_storage
grep -qx 'USE_TMPFS_RULES=false' settings
printf 'USE_TMPFS_RULES=true\nX=keep' > settings
for n in ruleset proxy_providers; do
 mkdir -p "$d/ram/$n"
 echo "data" > "$d/ram/$n/.test"
 ln -s "$d/ram/$n" "$n"
done
if (cp() { return 1; }; persist_storage); then exit 1; fi
test -L ruleset
grep -q true settings
persist_storage
persist_storage
grep -qx 'X=keep' settings
test "$(grep -c '^USE_TMPFS_RULES=' settings)" = 1
grep -qx 'USE_TMPFS_RULES=false' settings
for n in ruleset proxy_providers; do
 test ! -L "$n"
 grep -q data "$n/.test"
 grep -q data "$d/ram/$n/.test"
done
test -z "$(find . -name '.storage.*')"
echo storage_PASS
