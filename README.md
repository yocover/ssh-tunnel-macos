# SSH Tunnel for macOS

SSH Tunnel 是一款用 Swift 和 AppKit 编写的菜单栏工具，适合需要先连接 GlobalProtect VPN，再通过 `ssh -D` 使用 SOCKS5 代理的 Mac 用户。

当 SSH 因超时或 `Broken pipe` 退出时，应用会重新检查到跳板机的路由。确认流量经过 GlobalProtect 后，它会自动恢复隧道。VPN 掉线时，应用会关闭自己建立的 SSH 会话，等待 VPN 恢复。

<img src="docs/settings.png" width="548" alt="SSH 设置窗口，使用示例主机 jump.example.com 和本地端口 8080">

## 从源码构建

需要 macOS 13 或更高版本、Swift 5.9 或更高版本，以及 Xcode Command Line Tools。运行时使用 macOS 自带的 OpenSSH 和已安装的 GlobalProtect 客户端。

```sh
git clone https://github.com/yocover/ssh-tunnel-macos.git
cd ssh-tunnel-macos
bash scripts/build.sh
open "dist/SSH Tunnel.app"
```

如果 SwiftPM 默认构建引擎无法初始化，可以尝试 `bash scripts/build.sh --build-system native`。构建脚本会生成应用图标，打包 `.app` 并在本地签名。

## 首次连接

1. 在 GlobalProtect 客户端中连接 VPN。确认跳板机允许 SSH 动态端口转发，并能通过密钥登录。
2. 首次连接新主机时，先在终端核对服务器的主机密钥指纹。确认后，OpenSSH 会将记录保存在 `~/.ssh/known_hosts`。如果私钥有口令，请先通过 SSH agent 解锁。
3. 点击菜单栏的 **SSH → SSH 设置…**，将示例主机 `jump.example.com`、用户名 `demo` 和私钥路径 `~/.ssh/id_ed25519` 换成自己的配置，选择空闲的本地端口，点击 **保存并应用**。
4. 看到绿色 **↑ SSH** 后，在需要使用代理的客户端中选择 SOCKS5，填入 `127.0.0.1` 和设置中的端口。默认端口为 `8080`，也可以从菜单复制代理地址。

应用支持 IPv4 地址和能解析到 IPv4 的主机名，SSH 连接使用端口 `22`。应用以非交互模式调用 `/usr/bin/ssh`，使用 `-F /dev/null`、`-N -T` 和严格的主机密钥校验。请在设置中填写实际主机地址。连接参数和私钥文件路径保存在当前用户的 macOS 偏好设置里。

## 日常使用

- **查看连接状态**　菜单栏的 **↓ SSH** 表示代理暂不可用，点击可查看 VPN 状态、重试原因和端口占用情况。
- **显示网速**　在设置中勾选后，每约 3 秒更新一次 SSH 连接的平均下载和上传速度，包含协议开销。默认关闭。
- **暂停和恢复**　选择 **暂停隧道** 释放代理端口，选择 **启动隧道** 恢复自动连接。退出应用也会关闭它创建的隧道。

## 连接检查与排障

应用每约 3 秒检查目标路由、`utun` 接口和 GlobalProtect 的 `PanGPS` 进程。系统未提供接口归属时，应用会核对本次 `PanGPS` 启动后的本地连接日志、接口名和 IPv4 地址。SSH 启动失败后，重试间隔从 3 秒起逐次加倍，最长 60 秒。

| 菜单状态 | 可以检查的项目 |
| --- | --- |
| 等待 VPN | 确认目标主机能解析到 IPv4，且到目标的路由经过 GlobalProtect。客户端显示已连接时，分流规则仍可能让目标走其他接口。 |
| 端口已占用 | 检查之前手动启动的 `ssh -D` 会话，或在设置中改用其他本地端口。端口释放后应用会自动重试。 |
| 等待重试 | 查看菜单中的错误详情，检查私钥路径、SSH agent 和已记录的主机密钥。 |

在项目目录执行以下命令，可只读检查 VPN 和本地端口。隧道正常运行时，它自己也会占用该端口。

```sh
"dist/SSH Tunnel.app/Contents/MacOS/SSHTunnel" --status
```

## 回归测试

```sh
bash scripts/test-vpn.sh
```

测试使用模拟的路由、进程和日志数据，覆盖接口归属冲突、VPN 断开与恢复、日志轮转和进程重启等场景，离线即可运行。
