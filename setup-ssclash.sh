#!/bin/sh
# setup-ssclash.sh — установщик SSClash (ядро Mihomo/Clash.Meta) на OpenWrt 25 (apk)
# https://github.com/lastik9/openwrt-ssclash
#
# Запуск без аргументов показывает меню. Пункты:
#   1) Полная установка: панель + ядро + (спросит) проксирование «за белыми списками»
#   2) Только панель + ядро (установка/обновление до последних версий)
#   3) Доустановить проксирование «за белыми списками»
#   4) Убрать проксирование
#   5) Удалить SSClash (панель + ядро + конфиги)
#   6) Обновить только ядро Mihomo (в том числе при БС)
#   0) Выход
#
# Можно и без меню, аргументом: install | app | bypass | unbypass | uninstall | core
# Меню требует запуска файлом (sh setup-ssclash.sh), а не через '| sh'.
set -u

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[0;33m'; NC='\033[0m'
msg()  { printf "%b>>%b %s\n" "$GRN" "$NC" "$1"; }
warn() { printf "%b!!%b %s\n" "$YLW" "$NC" "$1"; }
die()  { printf "%b##%b %s\n" "$RED" "$NC" "$1" >&2; exit 1; }
ask() {
  while :; do
    printf "%b??%b %s [y/N]: " "$YLW" "$NC" "$1"
    read -r _a || return 1
    case "$_a" in
      [Yy]|[Yy][Ee][Ss]) return 0 ;;
      [Nn]|[Nn][Oo]|"") return 1 ;;
      *) warn "Ответ не распознан. Введи латинскую y или n. Enter — нет." ;;
    esac
  done
}

SSCLASH_REPO="zerolabnet/SSClash"
MIHOMO_REPO="MetaCubeX/mihomo"
CLASH_DIR="/opt/clash"
CLASH_BIN="$CLASH_DIR/bin/clash"
DEPS="curl kmod-nft-tproxy kmod-tun coreutils-base64"
BYPASS_FILE="/etc/profile.d/ssclash-proxy.sh"

# MIRROR: префикс-зеркало для GitHub на случай, когда провайдер режет github.com
# (в РФ доступность падает — выборочные обрывы CDN). Пусто = прямой GitHub.
# Оборачивает И api.github.com, И скачивание релизов. Примеры:
#   MIRROR=https://gh-proxy.com/ sh setup-ssclash.sh app      # публичный прокси
#   MIRROR=https://mirror.my.srv/ sh setup-ssclash.sh app     # свой reverse-proxy
# Альтернатива без правок скрипта — прогнать всё через свой заграничный сервер:
#   https_proxy=http://ЗАГРАН:PORT sh setup-ssclash.sh app
MIRROR="${MIRROR:-}"

# mirror_url: применить префикс-зеркало к ссылке (или вернуть как есть)
mirror_url() {
  case "$MIRROR" in
    "") echo "$1" ;;
    */) echo "${MIRROR}$1" ;;
    *)  echo "${MIRROR}/$1" ;;
  esac
}

# fetch: скачать с ретраями (гасит выборочные обрывы GitHub). $1=url $2=выходной файл
# --retry-all-errors: повтор даже при TLS-ресетах/HTTP-ошибках, типичных для троттлинга.
fetch() {
  curl -fL --retry 5 --retry-delay 2 --retry-connrefused --retry-all-errors \
    "$(mirror_url "$1")" -o "$2"
}

command -v apk >/dev/null 2>&1 || \
  die "apk не найден. Скрипт для OpenWrt >= 25 (apk). Для сборок на opkg он не предназначен."

# --- определение архитектуры для ядра Mihomo -------------------------------
# raw_arch: арка пакетов OpenWrt (aarch64_cortex-a53, mipsel_24kc, x86_64, ...)
raw_arch() {
  a="$(apk --print-arch 2>/dev/null)"
  [ -z "$a" ] && a="$(sed -n "s/^DISTRIB_ARCH='\(.*\)'/\1/p" /etc/openwrt_release 2>/dev/null)"
  [ -z "$a" ] && a="$(uname -m)"
  echo "$a"
}

# map_arch: OpenWrt-арка ($1) -> имя сборки ядра Mihomo
map_arch() {
  case "$1" in
    aarch64*|arm64*)                                echo "arm64" ;;
    x86_64*)                                        echo "amd64-compatible" ;;  # безопасно для любого x86
    i386*|i486*|i686*|x86*)                         echo "386" ;;
    arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_cortex-a17*|armv7*|armhf*)
                                                    echo "armv7" ;;
    arm_arm1176*|arm_bcm2708*|armv6*)               echo "armv6" ;;
    arm_arm926*|arm_fa526*|arm_mpcore*|arm_xscale*|arm_arm920*|armv5*|armel*|arm*)
                                                    echo "armv5" ;;
    mips64el*|mips64le*)                             echo "mips64le" ;;
    mips64*)                                        echo "mips64" ;;
    mipsel*|mipsle*)                                echo "mipsle-softfloat" ;;  # OpenWrt mips = softfloat
    mips*)                                          echo "mips-softfloat" ;;
    riscv64*)                                       echo "riscv64" ;;
    loongarch64*|loong64*)                          echo "loong64" ;;
    *) die "Не знаю арку '$1'. Задайте вручную: ARCH=arm64 sh setup-ssclash.sh" ;;
  esac
}

detect_arch() {
  if [ -n "${ARCH:-}" ]; then echo "$ARCH"; return; fi
  map_arch "$(raw_arch)"
}

# gh_asset: ссылка на ассет последнего релиза. $1 = repo, $2 = grep-шаблон
gh_asset() {
  curl -fsSL --retry 5 --retry-delay 2 --retry-all-errors \
    "$(mirror_url "https://api.github.com/repos/$1/releases/latest")" \
    | grep -o "https://[^\"]*$2" | head -n1
}

# --- шаги установки --------------------------------------------------------
module_active() {
  [ -d "/sys/module/$1" ] ||
    { [ "$1" = tun ] && [ -e /sys/class/misc/tun ]; } ||
    grep -q "/$1\.ko$" "/lib/modules/$(uname -r)/modules.builtin" 2>/dev/null
}

load_module() {
  module_active "$1" && return 0
  if ! reason="$(modprobe "$1" 2>&1)"; then
    module_active "$1" || warn "Не удалось загрузить $1: ${reason:-modprobe не сообщил причину}. Проверьте dmesg."
  fi
}

# SSClash создаёт каталоги при старте, но сам не переносит файлы из tmpfs.
persist_storage() (
  settings="$CLASH_DIR/settings"
  [ ! -L "$settings" ] && { [ ! -e "$settings" ] || [ -f "$settings" ]; } ||
    die "Нестандартный путь настроек: $settings"
  work="$(mktemp -d "$CLASH_DIR/.storage.XXXXXX")" || die "не удалось создать каталог для переноса"
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  if [ -f "$settings" ]; then
    awk '!/^USE_TMPFS_RULES=/' "$settings" > "$work/settings" || die "не удалось прочитать $settings"
  fi
  echo 'USE_TMPFS_RULES=false' >> "$work/settings" || die "не удалось записать настройки"
  chmod 600 "$work/settings" || die "не удалось защитить настройки"

  for name in ruleset proxy_providers; do
    path="$CLASH_DIR/$name"
    if [ -L "$path" ]; then
      [ "$(readlink "$path")" = "/tmp/clash/$name" ] || die "Нестандартная ссылка: $path"
      mkdir "$work/$name" || die "не удалось создать каталог $name"
      if [ -d "$path" ]; then
        cp -a "$path/." "$work/$name/" || die "не удалось скопировать $name из RAM"
      fi
    elif [ -e "$path" ] && [ ! -d "$path" ]; then
      die "Ожидался каталог: $path"
    fi
  done

  mv -f "$work/settings" "$settings" || die "не удалось заменить $settings"
  for name in ruleset proxy_providers; do
    [ -d "$work/$name" ] || continue
    path="$CLASH_DIR/$name"
    mv "$path" "$work/$name.link" || die "не удалось перенести ссылку $path"
    if ! mv "$work/$name" "$path"; then
      mv "$work/$name.link" "$path"
      die "не удалось перенести $name из RAM"
    fi
  done
  msg "Правила и подписки SSClash хранятся в постоянной памяти (tmpfs выключен)."
)

# Обновляем встроенную Zashboard до первого запуска Mihomo.
install_dashboard() (
  ui="$CLASH_DIR/ui"
  if [ -L "$ui" ] || ! grep -qi '<title>zashboard</title>' "$ui/index.html" 2>/dev/null; then
    warn "Штатная Zashboard не найдена. Содержимое $ui оставлено без изменений."
    exit 0
  fi
  msg "Обновляю Zashboard..."
  command -v unzip >/dev/null 2>&1 || apk add unzip </dev/null || exit 1
  work="$(mktemp -d "$CLASH_DIR/.zashboard.XXXXXX")" || exit 1
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  fetch https://api.github.com/repos/Zephyruso/zashboard/releases/latest "$work/release" || exit 1
  tag="$(jsonfilter -i "$work/release" -e '@.tag_name')" || exit 1
  echo "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || exit 1
  digest="$(jsonfilter -i "$work/release" -e '@.assets[@.name="dist-cdn-fonts.zip"].digest')" || exit 1
  echo "$digest" | grep -Eq '^sha256:[0-9a-f]{64}$' || exit 1
  fetch "https://github.com/Zephyruso/zashboard/releases/download/$tag/dist-cdn-fonts.zip" "$work/ui.zip" || exit 1
  actual="$(sha256sum "$work/ui.zip")" || exit 1
  [ "sha256:${actual%% *}" = "$digest" ] || { warn "SHA-256 Zashboard не совпадает."; exit 1; }
  unzip -qo "$work/ui.zip" -d "$work" </dev/null || exit 1
  dist="$work/dist"
  [ -d "$dist" ] && [ -z "$(find "$dist" -type l -print)" ] &&
    grep -qi '<title>zashboard</title>' "$dist/index.html" || exit 1
  js="$(grep -o 'assets/[a-zA-Z0-9_.-]*\.js' "$dist/index.html" | head -n1)"
  [ -n "$js" ] && [ -s "$dist/$js" ] || exit 1

  # Оба каталога на одном разделе. Не прерываем подмену между двумя mv.
  trap '' HUP INT TERM
  mv "$ui" "$work/previous" || exit 1
  if ! mv "$dist" "$ui"; then
    if ! mv "$work/previous" "$ui"; then
      trap - EXIT
      warn "Верни прежнюю панель из $work/previous в $ui."
    fi
    exit 1
  fi
  msg "Zashboard $tag установлена."
)

install_app() (
  msg "Обновляю список пакетов..."
  apk update </dev/null >/dev/null 2>&1 || die "apk update не удался"

  msg "Ставлю зависимости: $DEPS"
  apk add $DEPS </dev/null >/dev/null 2>&1 || die "не удалось поставить зависимости"

  # активируем свежеустановленные модули ядра, чтобы не требовать перезагрузку
  load_module tun
  load_module nft_tproxy

  msg "Ищу последнюю версию luci-app-ssclash..."
  APK_URL="$(gh_asset "$SSCLASH_REPO" "\.apk")"
  [ -n "$APK_URL" ] || die "не нашёл .apk (лимит GitHub API?). Повторите позже."
  msg "  $APK_URL"
  apk_dir="$(mktemp -d /tmp/ssclash-app.XXXXXX)" || die "не удалось создать временный каталог"
  apk_file="$apk_dir/luci-app-ssclash.apk"
  trap 'rm -f "$apk_file"; rmdir "$apk_dir"' EXIT
  trap 'exit 1' HUP INT TERM
  fetch "$APK_URL" "$apk_file" || die "скачивание .apk не удалось"
  apk add --allow-untrusted "$apk_file" </dev/null || die "установка .apk не удалась"
  msg "luci-app-ssclash установлен."
  persist_storage || exit 1
  install_dashboard || warn "Не удалось обновить Zashboard. Продолжаю установку SSClash."
)

install_core() (
  MARCH="$(detect_arch)" || exit 1
  if [ -n "${ARCH:-}" ]; then
    msg "Арка ядра (задана вручную ARCH): $MARCH"
  else
    msg "Арка OpenWrt: $(raw_arch)  ->  сборка Mihomo: $MARCH"
  fi
  msg "Ищу последнюю версию ядра Mihomo..."
  CORE_URL="$(gh_asset "$MIHOMO_REPO" "mihomo-linux-${MARCH}-v[0-9][^\"]*\.gz")"
  [ -n "$CORE_URL" ] || die "не нашёл ядро Mihomo для '$MARCH'"
  msg "  $CORE_URL"
  mkdir -p "$CLASH_DIR/bin" || die "не удалось создать каталог ядра"
  archive="$(mktemp /tmp/ssclash-core.XXXXXX)" || die "не удалось создать файл загрузки"
  staged=
  trap 'rm -f "$archive"; if [ -n "$staged" ]; then rm -f "$staged"; fi' EXIT
  trap 'exit 1' HUP INT TERM
  staged="$(mktemp "$CLASH_BIN.XXXXXX")" || die "не удалось создать временный файл ядра"
  fetch "$CORE_URL" "$archive" || die "скачивание ядра не удалось"
  gunzip -c "$archive" > "$staged" || die "распаковка ядра не удалась"
  [ -s "$staged" ] || die "архив содержит пустой файл ядра"
  chmod 755 "$staged" || die "не удалось сделать ядро исполняемым"
  [ ! -d "$CLASH_BIN" ] || die "$CLASH_BIN — каталог, замена ядра невозможна"
  mv -f "$staged" "$CLASH_BIN" || die "не удалось заменить ядро"
  msg "Ядро Mihomo установлено: $CORE_URL"
)

# Пункт 6 не зависит от apk update, SSH-профиля и таймаутов LuCI.
core_request() {
  case "$route" in
    proxy) set -- -x http://127.0.0.1:7890 --noproxy '' "$1" -o "$2" ;;
    direct) set -- --noproxy '*' "$1" -o "$2" ;;
    mirror) set -- --noproxy '*' "$(mirror_url "$1")" -o "$2" ;;
  esac
  curl -q -fsSL --proto '=https' --connect-timeout 8 --max-time "$limit" \
    --retry 1 --retry-delay 1 --retry-all-errors "$@"
}

core_release() {
  limit=20
  core_request "https://api.github.com/repos/$MIHOMO_REPO/releases/latest" "$tmp/release" || return 1
  tag="$(jsonfilter -i "$tmp/release" -e '@.tag_name')" || return 1
  echo "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || return 1
  asset="mihomo-linux-$arch-$tag.gz"
  digest="$(jsonfilter -i "$tmp/release" -e "@.assets[@.name=\"$asset\"].digest")" || return 1
  echo "$digest" | grep -Eq '^sha256:[0-9a-f]{64}$' || return 1
  if [ "$route" = mirror ]; then
    warn "И архив, и SHA-256 получены через $MIRROR. Независимой проверки GitHub нет."
    ask "Доверяешь зеркалу и хочешь продолжить?" || die "Обновление отменено"
  fi
  expected="${digest#sha256:}"
}

download_core_update() {
  expected=
  MIRROR="${MIRROR:-https://gh-proxy.com/}"
  for route in proxy direct mirror; do
    case "$route" in
      proxy) pidof clash >/dev/null 2>&1 || continue
             msg "Пробую через Mihomo на 127.0.0.1:7890..." ;;
      direct) msg "Пробую GitHub напрямую..." ;;
      mirror) msg "Пробую зеркало $MIRROR..." ;;
    esac
    # Сохраняем проверенные метаданные даже при смене способа загрузки.
    if [ -z "$expected" ] && ! core_release; then
      warn "Не удалось получить версию и SHA-256 для $arch."
      continue
    fi
    limit=300
    core_request "https://github.com/$MIHOMO_REPO/releases/download/$tag/$asset" "$tmp/core.gz" || continue
    actual="$(sha256sum "$tmp/core.gz")" || return 1
    [ "${actual%% *}" = "$expected" ] && return 0
    warn "SHA-256 архива не совпадает."
  done
  return 1
}

core_running() {
  for pid in $(pidof clash 2>/dev/null); do
    [ "/proc/$pid/exe" -ef "$CLASH_BIN" ] && return 0
  done
  return 1
}

restart_core() {
  /etc/init.d/clash restart </dev/null || return 1
  tries=10
  while [ "$tries" -gt 0 ]; do
    if core_running; then
      sleep 3
      core_running && return 0
    fi
    sleep 1
    tries=$((tries - 1))
  done
  return 1
}

finish_core_update() {
  trap '' HUP INT TERM
  if [ "$pending" = yes ] && ! [ "$CLASH_BIN" -ef "$backup" ]; then
    warn "Возвращаю предыдущее ядро..."
    if ! mv -f "$backup" "$CLASH_BIN"; then
      warn "Не удалось восстановить ядро. Резервная копия: $backup"
    elif [ "$running" = yes ] && ! restart_core; then
      warn "Файл восстановлен, но запуск не подтверждён. Проверь logread."
    else
      msg "Предыдущее ядро восстановлено."
    fi
  fi
  rm -rf "$tmp" "$stage"
}

update_core() (
  [ -f "$CLASH_BIN" ] && [ -x "$CLASH_BIN" ] && [ ! -L "$CLASH_BIN" ] &&
    [ -x /etc/init.d/clash ] || die "Нужна установленная панель и обычный исполняемый файл $CLASH_BIN"
  arch="$(detect_arch)" || exit 1
  case "$arch" in ''|*[!a-zA-Z0-9_-]*) die "Недопустимая архитектура" ;; esac
  backup="$CLASH_BIN.previous"
  [ ! -d "$backup" ] || die "$backup — каталог"
  stage="$CLASH_BIN.update"
  mkdir -m 700 "$stage" || die "Проверь место и отсутствие другого обновления: $stage"
  tmp=
  pending=no
  trap 'finish_core_update' EXIT
  trap 'exit 1' HUP INT TERM
  tmp="$(mktemp -d /tmp/ssclash-update.XXXXXX)" || die "Не удалось создать временный каталог"
  download_core_update || die "Не удалось скачать проверенный архив Mihomo"
  new="$stage/clash"
  gunzip -c "$tmp/core.gz" > "$new" && [ -s "$new" ] && chmod 755 "$new" ||
    die "Ошибка распаковки ядра. Проверь свободное место."
  version="$("$new" -v)" || die "Новое ядро не запускается"
  case "$version" in *" $tag "*) ;; *) die "Версия ядра не совпадает с $tag" ;; esac
  if cmp -s "$new" "$CLASH_BIN"; then
    msg "Уже установлен Mihomo $tag. Перезапуск не требуется."
    exit 0
  fi
  "$new" -t -d "$CLASH_DIR" </dev/null || die "Новое ядро не прошло проверку конфига"
  running=no
  if pidof clash >/dev/null 2>&1; then
    core_running || die "Запущен другой бинарник Clash. Проверь сервис."
    running=yes
  fi
  ln "$CLASH_BIN" "$stage/old" && mv -f "$stage/old" "$backup" ||
    die "Не удалось сохранить предыдущее ядро"
  pending=yes
  mv -f "$new" "$CLASH_BIN" || die "Не удалось заменить ядро"
  if [ "$running" = yes ]; then
    restart_core || die "Не удалось запустить новое ядро"
  fi
  pending=no
  msg "Установлен Mihomo $tag. Предыдущее ядро: $backup"
)

enable_bypass() {
  cat > "$BYPASS_FILE" << 'EOF' || die "не удалось записать $BYPASS_FILE"
# Добавлено openwrt-ssclash: трафик роутера (apk/curl) через локальный прокси Mihomo.
# Проверяем локальный HTTP-ответ без внешних запросов и пользовательского .curlrc.
if pidof clash >/dev/null 2>&1 &&
   curl -q --noproxy '*' --max-time 1 -sI http://127.0.0.1:7890/ >/dev/null 2>&1; then
  export http_proxy="http://127.0.0.1:7890"
  export https_proxy="http://127.0.0.1:7890"
  # LAN-адрес роутера берётся на лету через uci — без привязки к конкретному IP
  _lan="$(uci -q get network.lan.ipaddr 2>/dev/null)"
  _lan="${_lan%%/*}"
  export no_proxy="127.0.0.1,localhost,::1${_lan:+,$_lan}"
  unset _lan
fi
EOF
  chmod +x "$BYPASS_FILE" || die "не удалось изменить права $BYPASS_FILE"
  msg "Проксирование включено: создан $BYPASS_FILE"
  [ -x "$CLASH_BIN" ] || warn "Ядро ещё не установлено — пункт заработает после установки ядра и запуска Clash."
  warn "В конфиге Mihomo нужна строка 'mixed-port: 7890' и правило для домена"
  warn "  обновлений, напр. 'DOMAIN-SUFFIX,openwrt.org,PROXY' (см. README)."
  warn "Применится в НОВОЙ SSH-сессии или после перезагрузки."
}

disable_bypass() {
  if [ -f "$BYPASS_FILE" ]; then
    rm -f "$BYPASS_FILE" || die "не удалось удалить $BYPASS_FILE"
    msg "Проксирование выключено: $BYPASS_FILE удалён."
    warn "Переменные пропадут в НОВОЙ SSH-сессии (в текущей ещё живут)."
  else
    warn "Проксирование не было настроено ($BYPASS_FILE отсутствует)."
  fi
}

configure_autostart() {
  if [ ! -x /etc/init.d/clash ]; then
    warn "Не найден исполняемый /etc/init.d/clash. Проверь установку панели."
    return 0
  fi
  if /etc/init.d/clash enabled; then
    msg "Автозапуск Clash уже включён."
    return 0
  fi
  if [ ! -f "$CLASH_BIN" ] || [ ! -x "$CLASH_BIN" ]; then
    warn "После установки ядра и настройки конфига включи автозапуск: /etc/init.d/clash enable"
    return 0
  fi
  if ask "Включить автозапуск Clash при загрузке роутера?"; then
    /etc/init.d/clash enable && /etc/init.d/clash enabled ||
      die "Не удалось включить автозапуск Clash. Проверь /etc/init.d/clash enable"
    msg "Автозапуск Clash включён. До перезагрузки проверь конфиг в LuCI."
  else
    msg "Автозапуск выключен. Включить позже: /etc/init.d/clash enable"
  fi
}

final_hint() {
  echo
  configure_autostart
  echo
  msg "Установка завершена. Состояние Clash можно проверить в LuCI -> Services -> SSClash."
  warn "При первой установке загрузи конфиг Clash/Mihomo и запусти сервис в LuCI."
}

# --- действия (пункты меню) ------------------------------------------------
act_full() {
  install_app || exit 1
  echo
  if ask "Скачать ядро Mihomo сейчас через CLI? (иначе — кнопкой в LuCI)"; then
    install_core || exit 1
  else
    warn "Загрузка ядра пропущена. В LuCI: Services -> SSClash -> Settings ->"
    warn "  Mihomo Kernel Management -> \"Download Latest Kernel\"."
  fi
  echo
  warn "Обновления «за белыми списками»: трафик роутера (apk/curl) через прокси Mihomo,"
  warn "чтобы обновляться, когда провайдер режет OpenWrt/GitHub напрямую."
  if ask "Настроить проксирование трафика роутера?"; then
    enable_bypass
  fi
  final_hint
}

act_app() {
  install_app || exit 1
  echo
  if ask "Скачать ядро Mihomo сейчас через CLI? (иначе — кнопкой в LuCI)"; then
    install_core || exit 1
  else
    warn "Загрузка ядра пропущена. В LuCI: Services -> SSClash -> Settings ->"
    warn "  Mihomo Kernel Management -> \"Download Latest Kernel\"."
  fi
  final_hint
}

act_bypass()   { enable_bypass; }
act_unbypass() { disable_bypass; }

do_uninstall() {
  warn "Удаление SSClash: пакет luci-app-ssclash и каталог /opt/clash (конфиги и ядро)."
  ask "Точно удалить?" || { msg "Отменено."; return 0; }

  msg "Останавливаю и выключаю сервис..."
  if [ -x /etc/init.d/clash ]; then
    /etc/init.d/clash stop || {
      if pidof clash >/dev/null 2>&1; then
        die "не удалось остановить Clash"
      fi
    }
    /etc/init.d/clash disable || die "не удалось выключить автозапуск Clash"
  fi

  if apk info -e luci-app-ssclash >/dev/null; then
    msg "Удаляю пакет luci-app-ssclash..."
    apk del luci-app-ssclash </dev/null || die "не удалось удалить пакет luci-app-ssclash"
    if apk info -e luci-app-ssclash >/dev/null; then
      die "пакет luci-app-ssclash остался установленным"
    fi
  else
    rc=$?
    [ "$rc" -eq 1 ] || die "не удалось проверить установлен ли пакет luci-app-ssclash"
    msg "Пакет luci-app-ssclash уже отсутствует."
  fi

  msg "Удаляю каталог $CLASH_DIR (конфиги и ядро)..."
  rm -rf "$CLASH_DIR" || die "не удалось удалить $CLASH_DIR"

  if [ -f "$BYPASS_FILE" ]; then
    msg "Удаляю $BYPASS_FILE (проксирование трафика роутера)..."
    rm -f "$BYPASS_FILE" || die "не удалось удалить $BYPASS_FILE"
  fi

  # сброс кэша меню LuCI
  rm -f /tmp/luci-indexcache* 2>/dev/null
  rm -rf /tmp/luci-modulecache 2>/dev/null

  echo
  warn "Общесистемные зависимости могли ставить и другие сервисы, поэтому по умолчанию НЕ трогаю:"
  warn "  kmod-nft-tproxy, kmod-tun, coreutils-base64  (curl оставлю в любом случае)"
  if ask "Удалить эти зависимости тоже? Только если роутер выделен под SSClash"; then
    apk del kmod-nft-tproxy kmod-tun coreutils-base64 </dev/null ||
      die "SSClash удалён, но не удалось удалить общесистемные зависимости"
    msg "Зависимости удалены."
  fi

  echo
  msg "SSClash полностью удалён."
  if ask "Перезагрузить роутер сейчас?"; then
    reboot
  fi
}

# --- меню ------------------------------------------------------------------
menu() {
  while :; do
    if [ -f "$BYPASS_FILE" ]; then _bs="включено"; else _bs="выключено"; fi
    printf "\n"
    printf "  %bSSClash — установщик%b  (%s)\n" "$GRN" "$NC" "lastik9/openwrt-ssclash"
    printf "  проксирование «за белыми списками»: %s\n\n" "$_bs"
    echo   "  1) Полная установка: панель + ядро + проксирование (спросит)"
    echo   "  2) Только панель + ядро (установка/обновление)"
    echo   "  3) Доустановить проксирование «за белыми списками»"
    echo   "  4) Убрать проксирование"
    echo   "  5) Удалить SSClash (панель + ядро + конфиги)"
    echo   "  6) Обновить только ядро Mihomo (в том числе при БС)"
    echo   "  0) Выход"
    printf "  Выбор: "
    read -r _ch
    case "$_ch" in
      1) act_full ;;
      2) act_app ;;
      3) act_bypass ;;
      4) act_unbypass ;;
      5) do_uninstall ;;
      6) update_core || warn "Обновление не завершено." ;;
      0|q|Q|"") exit 0 ;;
      *) warn "Нет такого пункта: '$_ch'." ;;
    esac
  done
}

# --- разбор аргументов -----------------------------------------------------
case "${1:-menu}" in
  menu)
    if [ -t 0 ]; then
      menu
    else
      warn "Меню требует интерактивного ввода, а скрипт запущен через пайп."
      warn "Скачай файл и запусти его:"
      warn "  wget https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh"
      warn "  sh setup-ssclash.sh"
      warn "Либо укажи действие аргументом: install | app | bypass | unbypass | uninstall | core"
      exit 1
    fi ;;
  install)  act_full ;;
  app)      act_app ;;
  bypass)   act_bypass ;;
  unbypass) act_unbypass ;;
  core)     update_core ;;
  uninstall|remove) do_uninstall ;;
  *) die "Неизвестно: '$1'. Используй: (без аргумента) | install | app | bypass | unbypass | uninstall | core" ;;
esac
