#!/bin/sh
# Run from the repository root. No network or root access required.
set -eu
d=$(mktemp -d /tmp/ss-ui.XXXXXX)
trap 'rm -rf "$d"' EXIT
apk() { return 1; }
sed '/^# --- разбор/,$d' setup-ssclash.sh > "$d/functions"
. "$d/functions"
CLASH_DIR="$d"
mkdir "$d/ui"
echo '<title>zashboard</title> old' > "$d/ui/index.html"
if ! command -v sha256sum >/dev/null; then
  sha256sum() { shasum -a 256 "$@"; }
fi
printf archive > "$d/zip"
hash=$(sha256sum "$d/zip")
jsonfilter() {
  case "$*" in *tag_name*) echo v3.30.0 ;; *) echo "sha256:${hash%% *}" ;; esac
}
fetch() {
  case "$1" in
    */latest) echo '{}' > "$2" ;;
    */v3.30.0/dist-cdn-fonts.zip)
      case "$scenario" in
        broken) printf partial > "$2"; return 1 ;;
        checksum) printf corrupted > "$2" ;;
        *) cp "$d/zip" "$2" ;;
      esac ;;
    *) return 1 ;;
  esac
}
unzip() {
  [ "$scenario" != unzip ] || return 1
  mkdir -p "$4/dist/assets"
  echo '<title>zashboard</title><script src="/assets/app.js"></script>' > "$4/dist/index.html"
  if [ "$scenario" != missing ]; then echo test > "$4/dist/assets/app.js"; fi
}
mv() {
  if [ "$scenario" = rollback ] && [ "${1##*/}" = dist ]; then return 1; fi
  command mv "$@"
}
for scenario in broken checksum unzip missing rollback success; do
  if install_dashboard; then
    test "$scenario" = success
    test -s "$d/ui/assets/app.js"
  else
    test "$scenario" != success
    grep -q old "$d/ui/index.html"
  fi
  test -z "$(find "$d" -name '.zashboard.*')"
  echo "PASS $scenario"
done
