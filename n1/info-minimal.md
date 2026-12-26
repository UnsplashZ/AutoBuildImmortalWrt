# ImmortalWrt Minimal for Phicomm N1

面向家庭旁路由的精简版 N1 固件：保留 ImmortalWrt 基础系统/LuCI + 最新 Tailscale + momo (sing-box) + 晶晨宝盒（用于 eMMC 安装/备份/内核管理）。

## 默认配置

- 管理地址：`192.168.10.2/24`（由 workflow 输入的 `bypass_ip` 决定）
- 网关 / 上游 DNS：`192.168.10.1`（由 `main_router_ip` 决定）
- 网口：`eth0`（系统默认通过 `br-lan` 桥接 `eth0`）
- 本机 IPv6：已启用 `lan6` 接口（绑定 `@lan`，DHCPv6/SLAAC 客户端，不请求前缀委派，关闭源地址策略路由，忽略上游 IPv6 DNS），供 N1 本机的 momo（连接 IPv6 代理节点）和 Tailscale 使用；如需手动指定固定 IPv6 地址，可在 LuCI `网络 -> 接口 -> LAN6` 改为静态地址
- DHCP 服务：已关闭（DHCPv4/DHCPv6/RA/NDP 均关闭，旁路由不向局域网分配地址）
- 防火墙默认策略：input/output/forward 均为 ACCEPT；`lan` 区域已开启 IPv4 动态伪装（`masq=1`）和 MSS 钳制（`mtu_fix=1`），flow offloading 和 fullcone 已关闭
- 内核网络调优：已预置 `send_redirects=0`（避免单臂旁路由发送 ICMP 重定向）及 `fq` + `bbr` 拥塞控制
- 用户名：`root`，密码：`password`（首次登录后请修改）
- Tailscale 服务默认启用，MagicDNS 默认关闭（避免接管 dnsmasq/momo 的 DNS）；可在 Tailscale 页面调整
- `momo` 默认调优：文件句柄上限 `65536`，关闭局域网 IPv6 透明代理 / IPv6 DNS 劫持 / FakeIP Ping 劫持，停止时不清空日志；内置 `sing-box` 会在构建时自动替换为官方最新稳定版 `linux-arm64-musl`（支持 1.14+ 远程 SRS 与 `http_clients`）

## 已包含

- ImmortalWrt 24.10.x 默认基础包与 LuCI（含 firewall4、dnsmasq-full、dropbear、opkg、中文语言包、包管理器）
- `curl`、`openssh-sftp-server`
- Tailscale：官方 init/config + 社区版 LuCI 界面（中文）+ 构建时自动获取的最新稳定版静态二进制（默认来自 `pkgs.tailscale.com`，会覆盖 24.10.7 官方源里的 1.80.3）
- `momo` + `luci-app-momo`（sing-box 透明代理，含中文界面）+ 构建时自动获取的官方最新稳定版 `sing-box` 静态二进制（`linux-arm64-musl`，覆盖官方源的 1.12.x）
- `luci-app-amlogic` + `luci-i18n-amlogic-zh-cn`（晶晨宝盒：eMMC 安装、配置备份、内核/固件管理；会额外带入 `jq`、`losetup` 等依赖）
- eMMC 安装所需工具：`bash`、`btrfs-progs`、`dosfstools`、`fdisk`、`parted`、`pv`、`lsblk`、`uuidgen`
- flippy N1 辅助脚本所需 Perl 运行时（`perl` + 基础 `perlbase-*` 模块）
- `rpcd-mod-ucode`（Tailscale 社区版界面和晶晨宝盒的 rpcd ucode 插件）

## 未包含

- Docker、istore/store、filebrowser、filemanager、ttyd、diskman、argon 主题、N1 Wi-Fi 驱动
- 其他代理插件、mosdns、smartdns、samba、dufs 等

## 内核

由 `wukongdaily/flippy-openwrt-actions` 打包，workflow 会先解析所选系列的最新 flippy 内核并把确切版本号传给打包 action（默认 `6.18.y`，当前最新为 `6.18.68-flippy-95+`）。

## Tailscale 版本与更新

- Workflow 输入 `tailscale_version` 默认为 `latest`，每次构建时自动从 `https://pkgs.tailscale.com/stable/` 获取当前稳定版（当前为 `1.106.6`）；也可以填写固定版本号（如 `1.106.6`）。
- 更新方式一（推荐）：重新运行 workflow 构建新镜像。
- 更新方式二（运行中手动更新）：SSH 执行 `tailscale update --yes && /etc/init.d/tailscale restart`。Tailscale 官方静态二进制会下载带签名的 tarball 并替换 `/usr/sbin/tailscale`、`/usr/sbin/tailscaled`（已在 arm64 musl 环境验证 1.94.1 升级到 1.106.6）。注意 `opkg` 里记录的版本仍是 1.80.3，**不要执行 `opkg upgrade tailscale`**，否则会被换回旧版。
- 默认不配置自动更新任务；如需运行中自动更新，可自行在 LuCI 计划任务（crontab）中添加，例如每周一凌晨 4 点更新并重启服务：`0 4 * * 1 /usr/sbin/tailscale update --yes >/tmp/tailscale-update.log 2>&1 && /etc/init.d/tailscale restart`。

## 首次使用建议

1. 先将 `.img.gz` 写入 U 盘启动测试，确认正常后再写入 eMMC。
2. 写入 eMMC（从 U 盘系统 SSH 登录后）：
   - 命令行：`install-to-emmc.sh`（交互式）或 `openwrt-install-amlogic yes 11 auto btrfs`（N1 对应的型号 ID 为 11）
   - 或使用 LuCI 中的“晶晨宝盒”页面操作
   - 写入前建议先用晶晨宝盒或 `openwrt-backup` 备份旧系统配置
3. momo 默认未启用，请到 LuCI 中配置订阅并开启。
4. Tailscale：到 LuCI 的 Tailscale 页面点击登录完成认证。
   - 如需通过 Tailscale 访问家里局域网（子网路由）：在 Advertise Routes 里填写 `192.168.10.0/24`（按实际网段），保存并重载服务；点击页面里的“自动配置防火墙”（Auto Configure Firewall）创建 tailscale 防火墙区域以及 lan 与 tailscale 之间的转发；最后到 Tailscale 管理后台批准该子网路由。
   - 旧版 `luci-app-tailscale` 的 `/etc/config/tailscale` 配置项与社区版不同（例如旧的 `enabled`、`access`、`subnet_routes`、`flags`），不建议直接覆盖，请在新界面中重新设置。
   - 节点身份文件 `/etc/tailscale/tailscaled.state` 含节点私钥，切勿公开；如需保留原节点身份，可停止旧机 tailscaled 后复制到新机（旧机 1.94.1 到新版 1.106.6 一般兼容），如登录异常再删除该文件重新登录。
5. 网络与 DNS：
   - 主路由 DHCP 中为 `192.168.10.2` 做静态保留，或把该地址移出地址池；N1 本身已关闭 DHCP，由主路由继续分发地址。
   - 需要走旁路由的设备把网关和 DNS 指向 `192.168.10.2`（或在主路由 DHCP 中下发），否则不会经过 N1。
   - IPv6 注意：N1 仅作为 IPv6 客户端通过 `lan6` 获取自身 IPv6 访问能力，已关闭 DHCPv6/RA/NDP，不会给其他局域网设备下发 IPv6。
     - 主路由若想只让 N1 拥有 IPv6、其他设备保持纯 IPv4：推荐在主路由关闭 SLAAC，仅用有状态 DHCPv6 为 N1 做静态分配（或保留 IPv6 并在主路由规则中仅放行 N1），这样运营商动态前缀变更时 N1 可自动更新；若使用固定前缀或 ULA+NAT66，可在 LuCI 将 `LAN6` 改为静态地址。
     - 其他设备在没有 IPv6 地址时，发往 N1 的流量均为纯 IPv4，不会绕过旁路由；momo 无需开启局域网 IPv6 透明劫持。如希望网页直连优先 IPv4、同时允许代理节点走 IPv4/IPv6，可在 sing-box 的直连出站或 DNS 策略中设置 `prefer_ipv4`，节点域名解析保持双栈即可。
   - 防火墙的 flow offloading 和 fullcone 已默认关闭，请勿在 LuCI 里重新打开，否则可能绕过 momo 的透明代理规则。
6. momo / sing-box：
   - 构建时已自动集成官方最新稳定版 `sing-box`（`linux-arm64-musl`，当前 1.14.x），可直接导入使用 `http_clients` 与远程二进制 SRS 的订阅，无需手动拷贝 `.srs` 规则文件；注意不要用 `opkg upgrade sing-box` 覆盖回官方源的 1.12.x。
   - `dnsmasq` 已默认关闭 `authoritative`、`dns_redirect` 和 `rebind_protection`，`momo` 启用后会通过防火墙规则劫持 DNS；如需避免本地 53 劫持或将 dnsmasq 直接转发至 `127.0.0.1#1053`，可在配置好订阅并启动 momo 后再调整。
   - 从旧系统迁移 momo 时可参考备份 `/etc/config/momo`、`/etc/momo/`（订阅地址含 token，注意不要公开）。
7. 其他注意：
   - 首次登录后修改 root 密码。
   - 不要通过官方 opkg 源直接安装 `kmod-*`：官方源的 kmod 对应 6.6.159，而运行的是 flippy 6.18.x 内核，模块不匹配；momo/Tailscale 所需模块已内置。
   - 晶晨宝盒在线更新内核/固件前请先做备份；其在线“更新固件”会下载仓库里的预编译镜像，不一定是本项目的精简版，请谨慎使用。
