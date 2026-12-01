# 来源与许可

- EasyTier v2.6.4：LGPL-3.0，版权归 EasyTier 贡献者所有。`bin/` 中的程序未作修改，来自官方 `easytier-linux-aarch64-v2.6.4.zip`。完整许可证见同目录 `EasyTier-LICENSE`。
- 对应完整 Rust 源码附在工程 `vendor/EasyTier-v2.6.4-source.tar.gz`，来源和 SHA256 见 `vendor/manifest.json`。发行页：https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4 。
- 插件目录、启动钩子、dbus 元数据及 ASP 接口参考 https://github.com/koolshare/rogsoft 的 ZeroTier 插件。此工程的 Shell 控制器、页面、构建与测试均为新编写，没有复制上游闭源 ELF 控制器。
- `build.py` 的工作流程参考 https://github.com/Genius-Society/rogsoft_openlist/blob/main/build.py ，采用固定版本、SHA256 校验与 Python 标准库打包实现。
- 新增插件代码按 LGPL-3.0 发布。依赖库各自的许可随 EasyTier 上游源码、Cargo.toml 与 Cargo.lock 保留；本工程不改变上游的许可。

将安装包另行发布时，应同时提供本工程源码 ZIP（其中含对应 EasyTier 源码）及原有许可声明。
