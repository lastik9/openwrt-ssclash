# openwrt-ssclash

[Русский](https://github.com/lastik9/openwrt-ssclash/blob/main/README.md) · **English** · [中文](https://github.com/lastik9/openwrt-ssclash/blob/main/README.zh-CN.md)

Installer for **SSClash** — transparent censorship bypass on **OpenWrt 25 (apk)** via the **Mihomo (Clash.Meta)** core and the [luci-app-ssclash](https://github.com/zerolabnet/SSClash) web panel.

Choose **1** to install SSClash and update Zashboard. Download Mihomo now or later through LuCI. Choose **6** to update only the core.

[Changelog (Russian)](CHANGELOG.md) · [Releases and checksums](https://github.com/lastik9/openwrt-ssclash/releases)

## Why

[luci-app-ssclash](https://github.com/zerolabnet/SSClash) is a wrapper around the [Mihomo](https://github.com/MetaCubeX/mihomo) core that routes the router's traffic through a proxy (VLESS/Shadowsocks/Trojan, etc.) according to the rules in your config. Setting it up normally takes several manual steps with hardcoded package and core versions. This script removes the busywork: it grabs the **latest** versions of the panel and the core from GitHub and detects the router's architecture to pick the right Mihomo build.

## Requirements

- OpenWrt 25.x with the **apk** package manager (opkg-based builds are not supported).
- Internet access on the router at run time — packages, the panel and the core are downloaded from GitHub.
- Check space with `df -h /opt /tmp`. For example, Mihomo 1.19.35 arm64 takes about 55 MiB unpacked. Updates also require space for the new core and its archive.

## What the script does

1. `apk update`, installs dependencies (`curl`, `kmod-nft-tproxy`, `kmod-tun`, `coreutils-base64`) and loads the `tun`, `nft_tproxy` kernel modules — so no reboot is needed.
2. Resolves the latest **luci-app-ssclash** release via the GitHub API and installs it (`apk add --allow-untrusted`).
3. *(Optional, with confirmation)* detects the router's arch via `apk --print-arch`, finds the matching latest **Mihomo** core and unpacks it to `/opt/clash/bin/clash`.
4. The installer does not explicitly start or stop Clash or reboot the router. If the core is installed and autostart is off, the installer offers to enable it.

Options **1** and **2** automatically update the bundled [Zashboard](https://github.com/Zephyruso/zashboard) to the latest stable release. The installer downloads `dist-cdn-fonts.zip`, verifies SHA-256 and checks the dashboard files without starting Mihomo. It installs `unzip` if needed and leaves it installed. If the download fails, installation continues with the existing dashboard.

If you skip the core in step 3, the panel installs it in one click: **Services → SSClash → Settings → Mihomo Kernel Management → Download Latest Kernel** (it detects the arch on its own too).

On a fresh install the package may print `Clash binary not found` before the core downloads. After installation, check the version with `/opt/clash/bin/clash -v`.

## Installation

Run these commands over SSH on the router. A fresh install needs access to the OpenWrt package repositories.

```
wget -O setup-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh &&
sh setup-ssclash.sh
```

> **Download fails or drops (common in Russia)?** See the "If GitHub is throttled" section below — a one-paste install via a mirror.

This shows a menu:

```
  1) Full install: panel + core + proxying (asks)
  2) Panel + core only (install/update)
  3) Add "behind a whitelist" proxying
  4) Remove proxying
  5) Uninstall SSClash (panel + core + configs)
  6) Update only the Mihomo core (including on restricted networks)
  0) Exit
```

At **[y/N]** prompts, enter `y` or `yes` to confirm and `n` or `no` to decline. Input is case-insensitive. Enter means no. An unrecognized answer repeats the same question. After switching keyboard layouts, press **Ctrl+U** to clear the line if needed.

For a first install pick **1**. Options **3/4** are handy later: if you installed without proxying, you can add it (or remove it) separately without reinstalling everything. For the menu, run `sh setup-ssclash.sh` in an interactive terminal. If piping the script to `sh`, pass the action as an argument: `install`, `app`, `bypass`, `unbypass`, `uninstall`, `core`.

On a first install, open **Services → SSClash** in LuCI, upload your Clash/Mihomo configuration, and start the service from the panel or with:

```
/etc/init.d/clash start
```

In options **1** and **2**, answer `y` to enable Clash at boot. Press Enter to leave it off. If autostart is already enabled, the installer skips the prompt. If you install the core later through LuCI, run `/etc/init.d/clash enable` after testing your configuration.

In LuCI, **Stop** disables autostart and **Start** enables it. **Save & Restart Core** keeps the current boot setting. Check it with `/etc/init.d/clash enabled && echo enabled`.
Options **1** and **2** disable RAM storage on install and update (`USE_TMPFS_RULES=false`). Files from the standard links to `/tmp/clash` are copied to `/opt/clash/ruleset` and `/opt/clash/proxy_providers`. They survive reboots and use flash space.

Normally you don't need to set the arch — the script figures it out. The `ARCH=` prefix is only needed if autodetection got it wrong. It's set **at launch**, on the same line (it's an environment variable, not a separate step):

```
sh setup-ssclash.sh             # normal run — arch is detected automatically
ARCH=arm64 sh setup-ssclash.sh  # run with a forced arch
```

Possible `ARCH` values: `amd64-compatible`, `amd64`, `amd64-v3`, `386`, `arm64`, `armv7`, `armv6`, `armv5`, `mipsle-softfloat`, `mips-softfloat`, `mips64le`, `mips64`, `riscv64`, `loong64`.

## If GitHub is throttled (e.g. in Russia)

Since May 2026 GitHub access from Russia has been unstable — downloads may drop mid-transfer. The script already retries on its own, so re-running the install often just works. If it doesn't (usually `wget` fails on `raw.githubusercontent.com`), install via a GitHub mirror. Copy these two lines on the router:

```
wget -O setup-ssclash.sh https://gh-proxy.com/https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh
MIRROR=https://gh-proxy.com/ sh setup-ssclash.sh
```

The first line downloads the script itself through the mirror; the second runs it so that the panel, the kernel and all GitHub requests go through the mirror too. Then the usual menu opens — pick **1**.

`gh-proxy.com` is a public mirror and may be down; if so, substitute another ghproxy-compatible proxy (same format: a prefix before the full URL) or your own mirror.

**Your own server instead of a mirror.** If you have an overseas server with a proxy, run the install through it — then `MIRROR` isn't needed and `https_proxy` also tunnels `wget` itself:

```
https_proxy=http://HOST:PORT wget -O setup-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh
https_proxy=http://HOST:PORT sh setup-ssclash.sh
```

## Update only the Mihomo core (including on restricted networks)

Option **6** or `sh setup-ssclash.sh core` updates an installed core without reinstalling the panel or running `apk update`. On restricted networks, keep Mihomo running with `mixed-port: 7890` and route `github.com` and `githubusercontent.com` through a reachable node.

The script tries the local proxy, direct GitHub access, then `gh-proxy.com` (override with `MIRROR`). It reuses the SHA-256 digest from GitHub across attempts. If only the mirror can supply the digest, you must confirm that you trust it. Enter cancels the update.

The script checks the archive and binary version. An identical binary skips the restart. Before replacement, it tests the configuration and saves the previous binary as `/opt/clash/bin/clash.previous`. Allow space for both binaries and for the archive in `/tmp`. Restarting a running service briefly interrupts connections. If startup fails or the new process exits during the check, the script restores the old binary and attempts to restart it. A stopped service stays stopped.

## Updating from behind a whitelist

If your ISP blocks direct access to the OpenWrt/GitHub repositories (e.g. mobile internet in "whitelist" mode), you can update the router's packages through the Mihomo proxy that's already running: the router's own traffic (`apk`, `curl`) is sent to the local proxy at `127.0.0.1:7890`.

It's set up in two places.

**1. Mihomo config** (uploaded via LuCI — you edit it yourself). Open the local port and add a rule sending the update domains through the proxy node:

```yaml
mixed-port: 7890

rules:
  - DOMAIN-SUFFIX,openwrt.org,PROXY
  - DOMAIN-SUFFIX,github.com,PROXY
  - DOMAIN-SUFFIX,githubusercontent.com,PROXY
```

Replace `PROXY` with your group name and insert the rules above `MATCH` in your existing `rules` list.

Prefer binding the port to localhost only (`bind-address: 127.0.0.1`) so you don't turn the router into an open proxy on the LAN.

**2. The router's environment variables.** This is what `setup-ssclash.sh` does — during install it asks "Set up proxying of the router's traffic?" (menu option **1**). You can also add or remove it later via menu options **3/4** (or `sh setup-ssclash.sh bypass` / `unbypass`), without reinstalling everything. If you agree, it creates `/etc/profile.d/ssclash-proxy.sh`:

```sh
if pidof clash >/dev/null 2>&1 &&
   curl -q --noproxy '*' --max-time 1 -sI http://127.0.0.1:7890/ >/dev/null 2>&1; then
  export http_proxy="http://127.0.0.1:7890"
  export https_proxy="http://127.0.0.1:7890"
  # the router's LAN address is resolved on the fly via uci — no hardcoded IP
  _lan="$(uci -q get network.lan.ipaddr 2>/dev/null)"
  _lan="${_lan%%/*}"
  export no_proxy="127.0.0.1,localhost,::1${_lan:+,$_lan}"
  unset _lan
fi
```

At SSH login the profile checks for a Clash process and waits up to one second for an HTTP response from `127.0.0.1:7890`. It skips proxy setup if the process is absent, the port does not respond or `curl` is unavailable. The profile reads the LAN address for `no_proxy` via `uci`. Existing sessions keep their environment variables after Clash stops or the profile is removed.

For a one-off test without touching the profile, do the same in the current session:

```
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
apk update
```

The `/etc/profile.d/ssclash-proxy.sh` file is removed automatically by the uninstaller.

## Uninstall

All three uninstall entry points run the same logic.

- via menu option **5** in `setup-ssclash.sh`;
- by running `sh setup-ssclash.sh uninstall`;
- via the standalone uninstaller (on the router):

```
wget -O uninstall-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/uninstall-ssclash.sh &&
sh uninstall-ssclash.sh
```

The script asks for confirmation before removing SSClash, then separately offers to remove system-wide dependencies and reboot the router.

**Basic uninstall** (after confirmation) removes what belongs to SSClash specifically: the `luci-app-ssclash` package, the entire `/opt/clash` directory (the Mihomo core and your configs) and the LuCI menu cache. It also removes the proxy profile `/etc/profile.d/ssclash-proxy.sh` if present.

**Full uninstall** (if you answer "yes" to the dependency prompt) additionally removes the system packages SSClash pulled in to work:

- `kmod-tun` — kernel module for TUN interfaces;
- `kmod-nft-tproxy` — nftables module for transparent proxying;
- `coreutils-base64` — the base64 utility.

The catch is that these are **shared** packages: other things on the router may use them too (VPNs like OpenVPN/WireGuard setups, other proxies, various scripts). Remove them while something else relies on them, and that something breaks. So by default the script **keeps** them: they take up next to nothing and bother no one. Agree to remove them only if the router is dedicated to SSClash and you are sure nothing else uses them. `curl` is never removed — too many things need it.

## Architecture mapping

| OpenWrt (`apk --print-arch`)   | Mihomo build          |
| ------------------------------ | --------------------- |
| `aarch64_*`                    | `arm64`               |
| `x86_64`                       | `amd64-compatible`    |
| `i386_*`                       | `386`                 |
| `arm_cortex-a7/a9/a15…`        | `armv7`               |
| `arm_arm1176*` (Pi1/Zero)      | `armv6`               |
| `arm_mpcore/fa526/xscale…`     | `armv5`               |
| `mipsel_24kc`                  | `mipsle-softfloat`    |
| `mips_24kc`                    | `mips-softfloat`      |
| `mips64el_*` / `mips64_*`      | `mips64le` / `mips64` |
| `riscv64_*`                    | `riscv64`             |
| `loongarch64_*`                | `loong64`             |

## Credits

This project is just an installer. All the real work is done upstream:

- [zerolabnet/SSClash](https://github.com/zerolabnet/SSClash) — the luci-app-ssclash panel
- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) — the Clash.Meta core
- [fildunsky](https://github.com/fildunsky) — the "updating from behind a whitelist" idea (routing the router's own traffic through Mihomo)

The installed components are the property of their authors and are distributed under their own licenses. This license (MIT) covers only the code of this script.

## License

[MIT](LICENSE) © 2026 lastik9
