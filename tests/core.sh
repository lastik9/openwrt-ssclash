#!/bin/sh
# Run from the repository root. No network, root access or running service needed.
set -eu
d=$(mktemp -d /tmp/ssclash-test.XXXXXX)
trap 'rm -rf "$d"' EXIT
apk() { :; }
sed -e '/^# --- разбор/,$d' -e "s|/etc/init.d/clash|$d/service|g;s|/tmp/ssclash-update|$d/ssclash-update|g" setup-ssclash.sh > "$d/functions"
. "$d/functions"
CLASH_DIR="$d"
CLASH_BIN="$d/clash"
ARCH=arm64
MIRROR=
if ! command -v sha256sum >/dev/null; then
  sha256sum() { shasum -a 256 "$@"; }
fi
cat > "$d/candidate" <<'END'
#!/bin/sh
case "$1" in
 -v) echo "Mihomo Meta v1.2.3 linux arm64" ;;
 -t) test "$scenario" != badconfig ;;
 *) exit 1 ;;
esac
END
gzip -c "$d/candidate" > "$d/archive"
hash=$(sha256sum "$d/archive")
hash=${hash%% *}
cat > "$d/service" <<'END'
#!/bin/sh
test "$1" = restart || exit 1
echo restart >> "$d/restarts"
if [ "$scenario" = rollback ] && cmp -s "$d/clash" "$d/candidate"; then exit 1; fi
END
chmod +x "$d/service"
export d scenario
sleep() { :; }
pidof() { [ "$scenario" != stopped ]; }
core_running() { [ "$scenario" != unhealthy ] || ! cmp -s "$CLASH_BIN" "$d/candidate"; }
jsonfilter() {
  case "$*" in *tag_name*) echo v1.2.3 ;; *arm64-v1.2.3.gz*) echo "sha256:$hash" ;; *) return 1 ;; esac
}
curl() {
  case "$*" in
    *" -x http://127.0.0.1:7890 --noproxy  "*) via=proxy ;;
    *" --noproxy * https://gh-proxy.com/https://"*) via=mirror ;;
    *" --noproxy * https://"*) via=direct ;;
    *) return 1 ;;
  esac
  echo "$via" >> "$d/routes"
  while [ "$1" != -o ]; do shift; done
  case "$scenario:$via" in
    failed:*|mirror:proxy|mirror:direct|cancel:proxy|cancel:direct|direct:proxy) return 1 ;;
  esac
  case "$2" in
    */release) echo '{}' > "$2" ;;
    */core.gz)
      if [ "$scenario" = corrupt ] || [ "$scenario:$via" = retry:proxy ]; then
        echo broken > "$2"
      else
        cp "$d/archive" "$2"
      fi ;;
    *) return 1 ;;
  esac
}
for scenario in proxy direct retry mirror cancel failed corrupt badconfig rollback unhealthy stopped same; do
  echo old > "$CLASH_BIN"
  rm -f "$CLASH_BIN.previous"
  : > "$d/routes"
  : > "$d/restarts"
  answer=y
  case "$scenario" in cancel) answer=n ;; same) cp "$d/candidate" "$CLASH_BIN" ;; esac
  chmod +x "$CLASH_BIN"
  if printf '%s\n' "$answer" | update_core > "$d/output" 2>&1; then
    result=ok
  else
    result=fail
  fi
  case "$scenario" in
    cancel|failed|corrupt|badconfig|rollback|unhealthy)
      test "$result" = fail && grep -qx old "$CLASH_BIN" || { cat "$d/output"; exit 1; } ;;
    *) test "$result" = ok && cmp -s "$CLASH_BIN" "$d/candidate" || { cat "$d/output"; exit 1; }
       if [ "$scenario" != same ]; then grep -qx old "$CLASH_BIN.previous"; fi ;;
  esac
  case "$scenario" in
    rollback|unhealthy) count=2 ;;
    proxy|direct|retry|mirror) count=1 ;;
    *) count=0 ;;
  esac
  test "$(wc -l < "$d/restarts")" -eq "$count"
  case "$scenario" in
    retry) test "$(xargs < "$d/routes")" = 'proxy proxy direct' ;;
    mirror) test "$(xargs < "$d/routes")" = 'proxy direct mirror mirror' ;;
    stopped) test "$(xargs < "$d/routes")" = 'direct direct' ;;
  esac
  test ! -e "$CLASH_BIN.update"
  test -z "$(find "$d" -name 'ssclash-update.*')"
  echo "PASS $scenario"
done
