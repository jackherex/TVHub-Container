# TVHub 容器（TVHub 的电视端）

本项目 fork 自 [hubzzzgr/TVContainer](https://github.com/hubzzzgr/TVContainer)（提交 `ea9f442`），
后者基于 [LiveContainer](https://github.com/LiveContainer/LiveContainer)。两者均以 **AGPL-3.0** 授权，
本 fork 同样以 AGPL-3.0 发布，完整许可见 `LICENSE`。原作者的版权与署名全部保留。

## 相对上游的改动

- 传输协议（仍为 version 1，向下兼容）新增三个无负载请求：`listApps`、`info`、`deleteApp`（带 `bundleId`），
  供手机端列出 / 删除容器里的应用、读取证书状态。
- `uploadP12` 请求头可携带 `password`，在已双向认证的 TLS 通道里传输，电视上只需确认，不必用遥控器输入密码；
  已有证书时允许在电视确认后替换。
- 接收开关默认打开；界面改为中文；显示名改为「TVHub 容器」，Bundle ID 改为 `com.atvguanjia.container`。
- `tools/`：在 macOS 虚拟机上构建与测试的脚本。

## 与手机端的关系

手机端「TVHub」通过局域网协议与本应用通信，是独立程序，不包含本项目代码；它的安装包里附带了本项目编译好的 IPA，方便直接装到电视上，对应源码就是本仓库。

安装包下载与使用教程：https://github.com/jackherex/TVHub
