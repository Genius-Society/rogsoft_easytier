# rogsoft_easytier

面向 RT-AX86U ASUSWRT / 梅林改版 **Koolshare HND 软件中心**的 EasyTier 插件工程。插件版本 **1.0.0**，核心固定为官方 **EasyTier v2.6.4**（`2.6.4-8428a89d`）。

采用官方 `aarch64-unknown-linux-musl` 静态核心，无需在路由器安装 Rust 或额外 libc。服务控制器、ASP 页面、启动钩子和安装器均有可编辑源码；完整对应的 EasyTier Rust 源码也附在 `vendor/`。尚未在真实 RT-AX86U 上验证，已完成的验证范围见 [验证记录](docs/验证记录.md)。

## 构建与安装

构建仅依赖 Python 3.9+ 标准库，Linux、macOS 或 Windows 均可运行，无需 7z。工程已包含核心程序与固定的来源校验值，默认完全离线构建：

```bash
cd rogsoft_easytier
python3 build.py
```

输出文件：

| 文件                        | 用途                                                     |
| --------------------------- | -------------------------------------------------------- |
| `dist/easytier.tar.gz`      | 上传软件中心“离线安装”的安装包，保留文件名               |
| `dist/rogsoft_easytier.zip` | 完整工程，附同一次构建的安装包、核心二进制与对应上游源码 |
| `dist/SHA256SUMS`           | 交付文件校验值                                           |
| `dist/config.json.js`       | 本地生成的软件中心版本、页面入口和包校验元数据           |

在 RT-AX86U 软件中心选择离线安装，上传 `easytier.tar.gz`。安装后打开 **EasyTier** 页面。升级直接重新上传新版安装包，保留网络身份、密码与实例 UUID；卸载会清除这些配置。

安装器要求 ARM64 内核、Koolshare `base.sh`、TUN，以及 `dbus`、`nvram`、`cru`、`flock`、`iptables`、`ip`、`base64`、`sha256sum` 等固件工具。缺少工具、二进制不能运行或空间不足时，会在替换文件前退出。安装器预留约安装目录两倍加 2 MB 的可用空间。普通华硕原厂固件没有 Koolshare 软件中心，不能直接安装此包。

其他构建选项：

```bash
python3 build.py --verify-only
python3 build.py --output ./dist --no-source
python3 build.py --fetch
```

`--fetch` 只补充缺失的官方固定版本文件，不追踪 latest、不覆盖校验失败的现有文件。上游地址和 SHA256 固定在 `vendor/manifest.json`。ZIP 解压工具即使丢失执行权限，`build.py` 仍会按文件类型恢复安装包中的权限。可通过 `SOURCE_DATE_EPOCH` 控制归档时间；相同输入可重复生成相同安装包。

## 功能

- 一个独立 EasyTier 虚拟网络，支持加密、自动虚拟 IPv4 或固定 IPv4。
- TCP / UDP 节点入口，P2P 与共享节点中继，网络名、密码、节点名和 MTU 可配置。
- 本机服务启停、开机恢复、每 2 分钟检查并恢复意外退出的核心进程。
- 发布本地子网，使用 EasyTier 用户态 TCP / UDP / ICMP 代理。
- 可选主 LAN 到远端网络的转发与 NAT，以及虚拟网络到路由器本机的访问。
- 真实 CLI 节点、peer、route 查询及操作日志；页面状态自动刷新，不覆盖未保存的输入。
- 防火墙事件后重建独立 `ETKS_*` 链；停用及卸载时清理插件自己的规则。

页面仅接受明确端口的 `tcp://域名或IPv4:端口`、`udp://域名或IPv4:端口` 入口，最多 16 个。核心中的其他高级功能未全部暴露：当前页面不管理多实例、IPv6 隧道、WS / QUIC 入口、WireGuard 门户、Web 控制台、退出节点或任意自定义命令。

## 两地组网示例

| 配置          | A 路由器                       | B 节点或路由器                |
| ------------- | ------------------------------ | ----------------------------- |
| 网络名        | `office-private-unique`        | 与 A 相同                     |
| 网络密码      | 自设的同一强密码               | 与 A 相同                     |
| 固定虚拟 IPv4 | `10.144.144.1/24`              | `10.144.144.2/24`             |
| 发布本地子网  | `192.168.50.0/24`              | `192.168.60.0/24`（如需要）   |
| 连接节点      | 可达的自建入口或受信任共享节点 | 至少一个可达入口，可与 A 相同 |

1. 两端填写相同网络名和密码，虚拟 IP 各不相同。也可两端都选择自动分配。
2. 勾选启用，保存并应用。状态中的“进程运行中”仅表示核心存活；peer 表应出现其他节点，route 表应出现远端发布的子网。
3. 仅让远端访问 A 的 LAN 时，在 A 的“发布本地子网”填写 `192.168.50.0/24`。这是用户态代理，不要求远端修改网关。
4. A 的普通 LAN 设备要主动访问远端时，在 A 勾选“LAN 主动访问远端”；B 端须发布目标子网，LAN 设备以 A 为网关。插件只为主 LAN 添加到 `etks0` 的 NAT 和对应转发规则，不包含访客网络。
5. 同一 LAN 网段和虚拟网段不应重叠。此版本没有子网映射页面；两地 LAN 重叠时应先调整其中一端网段。

两端都没有公网地址时，需要先连接可达的共享节点或其他可达入口；插件不自动选择公共节点。自行搭建入口时，可留空连接节点并勾选放行监听端口，上级 NAT 仍需单独配置端口转发。默认禁用自动 UPnP、启用私有模式，不为无关网络提供公共共享中继。

“虚拟网络访问路由器”默认关闭：保留已有连接的响应，拒绝虚拟网卡上的其他本机访问；开启后放行本机服务。发布本地子网的用户态代理可能直接连接该子网内的路由器地址，这条代理路径不受虚拟网卡 INPUT 规则控制。

## 文件与维护

```text
rogsoft_easytier/
  build.py                       固定版本校验、离线 tar.gz 与源码 ZIP 构建
  easytier/
    install.sh / uninstall.sh    安装、升级回滚、卸载
    bin/                         官方 ARM64 静态 core、cli
    scripts/easytier_config.sh   API、启停、状态与定时任务入口
    scripts/easytier_lib.sh      校验、TOML、进程、防火墙实现
    init.d/                     开机与 NAT 事件钩子
    webs/Module_easytier.asp     软件中心页面
    res/                        页面逻辑与图标
    licenses/                   许可和第三方来源说明
  vendor/                       版本校验清单与对应 EasyTier 完整源码归档
  tests/                        BusyBox、打包、浏览器和实际核心验证
  docs/                         验证记录、开发说明、页面截图
```

路由器运行位置：

- 持久配置：`/koolshare/configs/easytier/`，目录权限 700，密码和 TOML 权限 600。
- 临时 PID、锁和操作日志：`/tmp/easytier/`；核心 warn 日志在其 `logs/` 下，每份 1 MB、保留 2 份；操作日志约 64 KB 后轮换。
- 虚拟网卡：`etks0`；管理 RPC：仅 `127.0.0.1:15888`。
- 网络密码不回填到页面，也不放入长期 dbus 配置；表单通过软件中心的一次性请求项传送并立即移除。Base64 仅用于传输编码，访问页面仍依赖路由器的登录与 HTTPS 设置。

SSH 常用命令：

```sh
/koolshare/scripts/easytier_config.sh status
/koolshare/scripts/easytier_config.sh restart
/koolshare/scripts/easytier_config.sh disable
/koolshare/bin/easytier-cli --rpc-portal 127.0.0.1:15888 peer
/koolshare/bin/easytier-cli --rpc-portal 127.0.0.1:15888 route
tail -n 80 /tmp/easytier/control.log
```

`disable` 会关闭开机启用与守护；`stop` 只停止本次进程，若启用仍为 1，守护会再次启动。主 LAN 转发要求固件处于启用 IPv4 转发的路由模式；插件不修改全局转发开关、系统 DNS 或默认网关。

源码开发和测试方式见 [开发说明](docs/开发说明.md)。上游及参考工程见 [第三方声明](easytier/licenses/THIRD_PARTY.md)。
