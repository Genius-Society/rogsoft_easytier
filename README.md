# Rogsoft EasyTier
[![license](https://img.shields.io/github/license/Genius-Society/rogsoft_easytier.svg)](./LICENSE)
[![Auto Release](https://github.com/Genius-Society/rogsoft_easytier/actions/workflows/auto-release.yml/badge.svg?branch=main)](https://github.com/Genius-Society/rogsoft_easytier/actions/workflows/auto-release.yml)
[![sf](https://img.shields.io/badge/archive-SourceForge-ff6600.svg)](https://sourceforge.net/projects/rogsoft-easytier/files)

适用于 ASUSWRT KoolShare/Softcenter 的 EasyTier 异地组网插件。插件遵循“薄适配”原则：EasyTier 负责配置解析和组网能力，插件只负责 Softcenter 集成、配置事务、服务生命周期和状态展示。

![](./easytier/res/icon-easytier.png)

> **NOTE:** 当前版本仅在 HND 平台的 ASUS RT-BE88U / RT-AX86U 上做过充分验证。其他平台和机型虽然提供了构建映射，但安装前请自行确认 CPU 架构并做好配置备份。

## 功能
- 使用 EasyTier 原生 TOML 配置
- 保存前由 `easytier-core --check-config` 校验 TOML
- 保存不影响当前实例，重启服务后应用新配置
- PID 校验、RPC 启动确认、超时停止和并发操作锁
- 查看本机、Peer、路由和核心日志
- 响应式 ASUS/Softcenter 原生管理页面
- 固定版本下载并校验 GitHub Release SHA-256 digest

## 界面预览
|                                      配置管理                                      |                                      网络状态                                       |                                     运行日志                                     |
| :--------------------------------------------------------------------------------: | :---------------------------------------------------------------------------------: | :------------------------------------------------------------------------------: |
| ![](https://github.com/drafens/koolshare-easytier/raw/main/docs/images/config.png) | ![](https://github.com/drafens/koolshare-easytier/raw/main/docs/images/network.png) | ![](https://github.com/drafens/koolshare-easytier/raw/main/docs/images/logs.png) |

## TOML 配置示例
以下配置用于展示常见的路由器组网方式。请按实际网络修改网络名称、密钥、Peer 地址和代理网段：

### 客户端配置示例
```toml
instance_name = "easytier-client"
hostname = "default"
dhcp = true
listeners = [
    "tcp://0.0.0.0:11010",
    "udp://0.0.0.0:11010",
    "wg://0.0.0.0:11011",
]

[network_identity]
network_name = "xxx"
network_secret = "xxx"

[[peer]]
uri = "tcp://easytier.weiai.org.cn:11010"

[[peer]]
uri = "udp://easytier.weiai.org.cn:11010"

[[peer]]
uri = "udp://easytier.weiai.org.cn:11011"

[flags]
encryption_algorithm = "aes-gcm"
latency_first = true
mtu = 1380
enable_kcp_proxy = true
enable_quic_proxy = true
need_p2p = true
lazy_p2p = true
default_protocol = "wg"
```

### 服务端配置示例
```toml
hostname = "easytier-server"
instance_name = "default"
dhcp = true
listeners = [
    "tcp://0.0.0.0:11010",
    "udp://0.0.0.0:11010",
    "wg://0.0.0.0:11011",
]

[network_identity]
network_name = "xxx"
network_secret = "xxx"

[flags]
encryption_algorithm = "aes-gcm"
latency_first = true
mtu = 1380
enable_kcp_proxy = true
enable_quic_proxy = true
need_p2p = true
lazy_p2p = true
default_protocol = "wg"
```

完整字段说明请参考 [EasyTier 配置文档](https://easytier.cn/guide/network/configurations.html)。

## 构建
```sh
python build.py
```

构建会检查版本元数据、二进制 ELF 架构，并生成商店所需 MD5 和额外的 SHA-256。

## 路由器路径
- 配置：`/koolshare/configs/easytier.toml`
- PID：`/var/run/easytier.pid`
- EasyTier核心日志，写入 `/tmp/easytier/easytier.log`；
- 插件Shell日志，写入 `/tmp/easytier/easytier-service.log`；
- 单文件约 1 MiB，并保留一个`.1` 的归档； 可在日志页面手动清理；

普通卸载保留用户配置。仅显式执行卸载脚本的 `purge` 模式时删除配置。

## 致谢
 - <https://github.com/EasyTier/EasyTier>
 - <https://github.com/drafens/koolshare-easytier>

## 许可证
插件采用 [LGPL-3.0](./LICENSE)。EasyTier 核心由 [EasyTier](https://github.com/EasyTier/EasyTier) 项目提供并遵循其许可证。
