#!/bin/sh
set -eu
d=$(mktemp -d /tmp/ssboot.XXXXXX)
trap 'rm -rf "$d"' EXIT
apk() { :; }
sed -e '/^# --- разбор/,$d' -e "s|/etc/init.d/clash|$d/init|g" setup-ssclash.sh > "$d/lib"
. "$d/lib"
CLASH_BIN="$d/core"
export d
cat > "$d/init" <<'EOF'
#!/bin/sh
case "$1" in
 enabled) test -f "$d/enabled";;
 enable) echo enable >> "$d/calls"; case "$mode" in error) exit 1;; silent) exit 0;; *) touch "$d/enabled";; esac;;
 *) exit 2;;
esac
EOF
chmod +x "$d/init"
install_app() { :; }
enable_bypass() { echo "unexpected proxy prompt response" >&2; exit 1; }
install_core() { touch "$CLASH_BIN"; chmod +x "$CLASH_BIN"; }
export mode=normal
printf 'n\n' | act_app >"$d/out"
grep -q 'После установки ядра' "$d/out"
printf '%b' '\0320y\ny\nn\n\n' | act_full >"$d/out"
test ! -e "$d/calls"
test -x "$CLASH_BIN"
test "$(grep -c 'Скачать ядро' "$d/out")" -eq 2
printf 'y\ny\n' | act_app >"$d/out"
test -f "$d/enabled"
printf 'n\nn\n' | act_full >"$d/out"
grep -q 'уже включён' "$d/out"
test "$(wc -l < "$d/calls")" -eq 1
rm "$d/enabled"
for mode in silent error; do
 if printf 'y\nn\ny\n' | act_full >"$d/out" 2>&1; then exit 1; fi
 grep -q 'Не удалось включить' "$d/out"
done
echo PASS-autostart
