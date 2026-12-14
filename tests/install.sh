#!/bin/sh
set -eu
d=$(mktemp -d /tmp/ss-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
apk() { case "$*" in *--allow-untrusted*) test -s "$3" && test "$mode" != reject;; *) return 0;; esac; }
sed -e '/^# --- разбор/,$d' -e "s|/tmp/ssclash-|$d/ssclash-|g;s|/sys/|$d/sys/|g;s|/lib/modules/|$d/lib/modules/|g;s|/opt/clash|$d/clash|g;s|/etc/profile.d/|$d/|g" setup-ssclash.sh > "$d/functions"
. "$d/functions"
mkdir -p "$CLASH_DIR"
ARCH=arm64
gh_asset() { echo mock; }
modprobe() { echo "failure $1" >&2; return 1; }
fetch() {
 case "$mode" in
 bad) echo bad > "$2";;
 empty) gzip -c </dev/null > "$2";;
 core) echo new | gzip -c > "$2";;
 *) echo partial > "$2"; test "$mode" != partial;;
 esac
}
fail() { cat "$d/log"; exit 1; }
for mode in partial reject ok; do
 if install_app >"$d/log" 2>&1; then test "$mode" = ok || fail; else test "$mode" != ok || fail; fi
 grep -q 'tun: failure tun' "$d/log" || fail
 grep -q 'nft_tproxy: failure nft_tproxy' "$d/log" || fail
 test -z "$(find "$d" -name 'ssclash-app.*')" || fail
done
mkdir -p "$d/sys/module/tun" "$d/lib/modules/$(uname -r)"
echo kernel/net/nft_tproxy.ko > "$d/lib/modules/$(uname -r)/modules.builtin"
install_app >"$d/log" 2>&1
if grep -q failure "$d/log"; then fail; fi
mkdir -p "$CLASH_BIN"
mode=core
if install_core >"$d/log" 2>&1; then fail; fi
grep -q каталог "$d/log" || fail
rmdir "$CLASH_BIN"
echo old >"$CLASH_BIN"
for mode in bad empty; do
 if install_core >"$d/log" 2>&1; then fail; fi
 grep -q old "$CLASH_BIN" || fail
done
mode=core
install_core >"$d/log" 2>&1
test -x "$CLASH_BIN" && grep -q new "$CLASH_BIN" || fail
test -z "$(find "$d" -name 'clash.*' -o -name 'ssclash-core.*')" || fail
enable_bypass >/dev/null
pidof() { test "$mode" != stopped; }
curl() { test "$mode" != closed; }
uci() { echo 192.0.2.1/24; }
unset http_proxy https_proxy
for mode in stopped closed open; do
 . "$BYPASS_FILE"
 if test "$mode" = open; then test "$https_proxy" = http://127.0.0.1:7890; test "$no_proxy" = "127.0.0.1,localhost,::1,192.0.2.1"; else test -z "${http_proxy-}${https_proxy-}"; fi
done
echo PASS
