# openwrt-ssclash

[Русский](https://github.com/lastik9/openwrt-ssclash/blob/main/README.md) · [English](https://github.com/lastik9/openwrt-ssclash/blob/main/README.en.md) · **中文**

**SSClash** 安装脚本 —— 在 **OpenWrt 25 (apk)** 上通过 **Mihomo (Clash.Meta)** 内核与 [luci-app-ssclash](https://github.com/zerolabnet/SSClash) 网页面板实现透明的翻墙分流。

选择 **1** 安装 SSClash 并更新 Zashboard。可立即下载 Mihomo 内核，也可稍后通过 LuCI 下载。仅更新内核请选择 **6**。

[更新日志（俄语）](CHANGELOG.md) · [发布版本和校验值](https://github.com/lastik9/openwrt-ssclash/releases)

## 为什么

[luci-app-ssclash](https://github.com/zerolabnet/SSClash) 是 [Mihomo](https://github.com/MetaCubeX/mihomo) 内核的封装，它按照你配置中的规则，将路由器流量经代理（VLESS/Shadowsocks/Trojan 等）转发。常规安装需要多个手动步骤，且写死了软件包和内核版本。本脚本省去这些琐事：自动从 GitHub 获取面板与内核的**最新**版本，并自动识别路由器架构以选择正确的 Mihomo 构建。

## 环境要求

- 使用 **apk** 包管理器的 OpenWrt 25.x（不支持基于 opkg 的固件）。
- 运行时路由器需能访问互联网 —— 软件包、面板和内核均从 GitHub 下载。
- 用 `df -h /opt /tmp` 检查空间。例如，Mihomo 1.19.35 arm64 解压后约占 55 MiB。更新时还要为新内核和压缩包预留空间。

## 脚本做了什么

1. 执行 `apk update`，安装依赖（`curl`、`kmod-nft-tproxy`、`kmod-tun`、`coreutils-base64`）并加载 `tun`、`nft_tproxy` 内核模块 —— 从而无需重启。
2. 通过 GitHub API 解析 **luci-app-ssclash** 的最新版本并安装（`apk add --allow-untrusted`）。
3. *（可选，需确认）* 通过 `apk --print-arch` 识别路由器架构，找到对应的最新 **Mihomo** 内核并解压到 `/opt/clash/bin/clash`。
4. 安装脚本不会主动启动或停止 Clash，也不会重启路由器。如果已安装内核且尚未开启自启，脚本会询问是否启用开机自启。

选项 **1** 和 **2** 会自动将内置的 [Zashboard](https://github.com/Zephyruso/zashboard) 更新到最新稳定版。脚本无需启动 Mihomo 即可下载 `dist-cdn-fonts.zip`、校验 SHA-256 并检查面板文件。需要时会安装并保留 `unzip`。下载失败时，保留原面板并继续安装。

如果在第 3 步跳过了内核，面板可一键安装：**Services → SSClash → Settings → Mihomo Kernel Management → Download Latest Kernel**（它同样会自动识别架构）。

首次安装时，软件包可能会在下载内核前提示 `Clash binary not found`。安装后运行 `/opt/clash/bin/clash -v` 检查版本。

## 安装

在路由器上通过 SSH 运行以下命令。首次安装需要能够访问 OpenWrt 软件源。

```
wget -O setup-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh &&
sh setup-ssclash.sh
```

> **下载失败或中断（在俄罗斯常见）？** 见下方“如果 GitHub 被限速”一节——通过镜像一次粘贴即可安装。

运行后会显示菜单：

```
  1) 完整安装：面板 + 内核 + 代理（会询问）
  2) 仅面板 + 内核（安装/更新）
  3) 追加“白名单限制下更新”代理
  4) 移除代理
  5) 卸载 SSClash（面板、内核和配置）
  6) 仅更新 Mihomo 内核（适用于白名单网络）
  0) 退出
```

遇到 **[y/N]** 提示时，输入英文字母 `y` 或 `yes` 确认，输入 `n` 或 `no` 拒绝，大小写均可。直接回车表示拒绝。输入无法识别时，脚本会重复同一问题。切换键盘布局后，可按 **Ctrl+U** 清空当前行。

首次安装选 **1**。选项 **3/4** 便于日后使用：若安装时未启用代理，可单独追加（或移除），无需重装全部。在交互式终端中运行 `sh setup-ssclash.sh` 即可打开菜单。通过管道传给 `sh` 时，请用参数指定动作：`install`、`app`、`bypass`、`unbypass`、`uninstall`, `core`。

首次安装时，在 LuCI 中打开 **Services → SSClash**，上传 Clash/Mihomo 配置，再通过面板或以下命令启动服务：

```
/etc/init.d/clash start
```

在选项 **1** 和 **2** 中，输入 `y` 启用 Clash 开机自启，直接按回车则保持关闭。若已启用，脚本会跳过此提示。若稍后通过 LuCI 安装内核，请在验证配置后执行 `/etc/init.d/clash enable`。

在 LuCI 中，**Stop** 会关闭开机自启，**Start** 会开启。**Save & Restart Core** 保留当前自启设置。运行 `/etc/init.d/clash enabled && echo enabled` 检查。
选项 **1** 和 **2** 在安装和更新时会关闭内存存储（`USE_TMPFS_RULES=false`）。脚本将通过默认符号链接指向 `/tmp/clash` 的文件复制到 `/opt/clash/ruleset` 和 `/opt/clash/proxy_providers`。这些文件在重启后仍会保留，并占用闪存空间。

通常无需指定架构 —— 脚本会自动识别。只有当自动识别有误时才需要 `ARCH=` 前缀。它在**启动时**、在同一行中设置（这是环境变量，而非单独的步骤）：

```
sh setup-ssclash.sh             # 普通运行 —— 自动识别架构
ARCH=arm64 sh setup-ssclash.sh  # 以强制指定的架构运行
```

`ARCH` 可选值：`amd64-compatible`、`amd64`、`amd64-v3`、`386`、`arm64`、`armv7`、`armv6`、`armv5`、`mipsle-softfloat`、`mips-softfloat`、`mips64le`、`mips64`、`riscv64`、`loong64`。

## 如果 GitHub 被限速（例如在俄罗斯）

自 2026 年 5 月起，从俄罗斯访问 GitHub 不稳定——下载可能中途中断。脚本已内置自动重试，通常重新运行安装即可。若仍不行（通常是 `wget` 在 `raw.githubusercontent.com` 上失败），请通过 GitHub 镜像安装。在路由器上复制这两行：

```
wget -O setup-ssclash.sh https://gh-proxy.com/https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh
MIRROR=https://gh-proxy.com/ sh setup-ssclash.sh
```

第一行通过镜像下载脚本本身；第二行运行它，使面板、内核以及所有对 GitHub 的请求也都走镜像。随后会打开常规菜单——选择 **1**。

`gh-proxy.com` 是公共镜像，可能不可用；届时可替换为其他兼容 ghproxy 的代理（格式相同：在完整 URL 前加前缀）或你自己的镜像。

**用自己的服务器代替镜像。** 如果你有带代理的海外服务器，可让安装走它——这样就不需要 `MIRROR`，`https_proxy` 也会为 `wget` 本身建立隧道：

```
https_proxy=http://HOST:PORT wget -O setup-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/setup-ssclash.sh
https_proxy=http://HOST:PORT sh setup-ssclash.sh
```

## 仅更新 Mihomo 内核（适用于白名单网络）

选项 **6** 或 `sh setup-ssclash.sh core` 仅更新已安装的内核，不重装面板，也不执行 `apk update`。在白名单网络下，请保持 Mihomo 运行，设置 `mixed-port: 7890`，并确保 `github.com` 和 `githubusercontent.com` 通过可用节点访问。

脚本依次尝试本地代理、直连 GitHub 和镜像 `gh-proxy.com`（可通过 `MIRROR` 更换）。若已从 GitHub 获取 SHA-256，后续尝试将继续使用该值。若只能从镜像获取校验值，脚本会询问是否信任镜像，直接回车即可取消。

脚本会校验压缩包和内核版本。若文件相同，则跳过重启。替换前会测试配置并将旧内核保存到 `/opt/clash/bin/clash.previous`。请预留两个内核的存储空间及 `/tmp` 中的压缩包空间。重启正在运行的服务会短暂中断连接。若启动失败或新进程在检查期间退出，脚本会恢复旧内核并尝试重新启动。原本停止的服务将保持停止。

## 在白名单限制下更新

如果运营商屏蔽了对 OpenWrt/GitHub 软件源的直接访问（例如处于“白名单”模式的移动网络），可以通过已经在运行的 Mihomo 代理来更新路由器的软件包：把路由器自身的流量（`apk`、`curl`）发送到本地代理 `127.0.0.1:7890`。

需要在两处进行设置。

**1. Mihomo 配置**（通过 LuCI 上传，由你自己编辑）。开放本地端口，并添加一条把更新域名经代理节点转发的规则：

```yaml
mixed-port: 7890

rules:
  - DOMAIN-SUFFIX,openwrt.org,PROXY
  - DOMAIN-SUFFIX,github.com,PROXY
  - DOMAIN-SUFFIX,githubusercontent.com,PROXY
```

将 `PROXY` 替换为自己的策略组名称，在现有 `rules` 列表的 `MATCH` 之前插入这些规则。

建议只将该端口绑定到本地（`bind-address: 127.0.0.1`），以免把路由器变成局域网中的开放代理。

**2. 路由器的环境变量。** 这一步由 `setup-ssclash.sh` 完成 —— 安装时它会询问“是否设置路由器流量代理？”（菜单选项 **1**）。日后也可通过菜单选项 **3/4**（或 `sh setup-ssclash.sh bypass` / `unbypass`）单独追加或移除，无需重装全部。若同意，则创建 `/etc/profile.d/ssclash-proxy.sh`：

```sh
if pidof clash >/dev/null 2>&1 &&
   curl -q --noproxy '*' --max-time 1 -sI http://127.0.0.1:7890/ >/dev/null 2>&1; then
  export http_proxy="http://127.0.0.1:7890"
  export https_proxy="http://127.0.0.1:7890"
  # 路由器的 LAN 地址通过 uci 实时获取 —— 不写死 IP
  _lan="$(uci -q get network.lan.ipaddr 2>/dev/null)"
  _lan="${_lan%%/*}"
  export no_proxy="127.0.0.1,localhost,::1${_lan:+,$_lan}"
  unset _lan
fi
```

通过 SSH 登录时，配置文件检查 Clash 进程，并等待 `127.0.0.1:7890` 的 HTTP 响应，最多等待一秒。如果进程不存在、端口无响应或缺少 `curl`，则跳过代理设置。配置文件通过 `uci` 获取用于 `no_proxy` 的局域网地址。停止 Clash 或移除配置文件后，已打开的会话仍会保留环境变量。

若想一次性测试而不改动配置文件，可在当前会话中执行相同操作：

```
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
apk update
```

`/etc/profile.d/ssclash-proxy.sh` 文件会由卸载脚本自动删除。

## 卸载

以下三种方式使用相同的卸载逻辑。

- 通过 `setup-ssclash.sh` 菜单中的选项 **5**；
- 运行 `sh setup-ssclash.sh uninstall`；
- 通过独立的卸载脚本（在路由器上）：

```
wget -O uninstall-ssclash.sh https://raw.githubusercontent.com/lastik9/openwrt-ssclash/main/uninstall-ssclash.sh &&
sh uninstall-ssclash.sh
```

脚本会先确认是否卸载 SSClash，再分别询问是否移除系统级依赖和重启路由器。

**普通卸载**（确认后）移除专属于 SSClash 的内容：`luci-app-ssclash` 软件包、整个 `/opt/clash` 目录（Mihomo 内核和你的配置）以及 LuCI 菜单缓存。如果存在代理配置文件 `/etc/profile.d/ssclash-proxy.sh`，也会将其删除。

**彻底卸载**（若对依赖提示回答“是”）会额外移除 SSClash 为运行而安装的系统软件包：

- `kmod-tun` —— TUN 接口的内核模块；
- `kmod-nft-tproxy` —— 用于透明代理的 nftables 模块；
- `coreutils-base64` —— base64 工具。

问题在于这些是**共享**软件包：路由器上的其他组件也可能用到它们（OpenVPN/WireGuard 之类的 VPN、其他代理、各种脚本）。若在其他组件仍依赖它们时将其移除，那些组件就会出问题。因此脚本默认**保留**它们：占用空间微乎其微，也不妨碍任何东西。只有当路由器专用于 SSClash、且你确定再无他用时，才同意移除。`curl` 在任何情况下都不会被移除 —— 太多东西需要它。

## 架构对照

| OpenWrt (`apk --print-arch`)   | Mihomo 构建           |
| ------------------------------ | --------------------- |
| `aarch64_*`                    | `arm64`               |
| `x86_64`                       | `amd64-compatible`    |
| `i386_*`                       | `386`                 |
| `arm_cortex-a7/a9/a15…`        | `armv7`               |
| `arm_arm1176*`（Pi1/Zero）     | `armv6`               |
| `arm_mpcore/fa526/xscale…`     | `armv5`               |
| `mipsel_24kc`                  | `mipsle-softfloat`    |
| `mips_24kc`                    | `mips-softfloat`      |
| `mips64el_*` / `mips64_*`      | `mips64le` / `mips64` |
| `riscv64_*`                    | `riscv64`             |
| `loongarch64_*`                | `loong64`             |

## 致谢

本项目只是一个安装器。真正的工作都在上游完成：

- [zerolabnet/SSClash](https://github.com/zerolabnet/SSClash) —— luci-app-ssclash 面板
- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo) —— Clash.Meta 内核
- [fildunsky](https://github.com/fildunsky) —— “在白名单限制下更新”的思路（将路由器自身流量经 Mihomo 代理）

所安装的组件归各自作者所有，并按其各自的许可证分发。本许可证（MIT）仅涵盖本脚本的代码。

## 许可证

[MIT](LICENSE) © 2026 lastik9
