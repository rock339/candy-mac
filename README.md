# candy-mac

**版本：0.1.0**

macOS 上的 candy 组网客户端。协议核心复用 [candy-go](https://github.com/rock339/candy-go) 0.2.1，
隧道由 root 守护进程创建 utun，界面是菜单栏 App。

> 当前状态：P0–P4 已完成，utun、路由与跨设备连通已在 macOS 实机验证；
> 界面按桌面端信息架构重做，性能与细节持续打磨。方案与取舍见 [docs/PLAN.md](docs/PLAN.md)。

## 特性

- 与 candy-go / cacao 互通：WebSocket 认证、VMAC、DHCP 地址下发、STUN/UDP 打洞、
  AES-256-GCM、MULTI/JOIN 中继、服务端系统路由下发。
- 只承载虚拟网段，不接管默认路由、不改 DNS，可与其它 VPN/代理共存。
- 菜单栏常驻 + 主窗口四页（本机 / 设备 / 配置 / 日志）+ 设置窗口。
- 多套配置，密码存登录钥匙串；开机自动连接、登录时启动。
- 设备页展示对端状态、延迟与端点；日志页提供实时日志、状态快照与一键复制。

## 架构

```
CandyMac.app（用户权限）
  ├─ SwiftUI 菜单栏 / 主窗口
  ├─ 配置文件 ~/Library/Application Support/CandyMac/profiles.json
  ├─ 密码 → 登录钥匙串
  └─ Unix socket（NDJSON）
        │
com.rock339.candy.helper（root，launchd）
  ├─ candy-go 0.2.1 协议核心
  ├─ utunN 创建、ifconfig 配址、/sbin/route 下发
  └─ 日志 /Library/Logs/CandyMac/app.log
        │
   cacao 服务端
```

控制接口只包含连接/断开/状态/对端/日志/诊断/卸载七个命令，socket 侧还会校验调用方必须是
root 或当前控制台用户。

## 目录

```
core/        candy-go 0.2.1 快照 + darwin 适配 + candyd / candy-mac-core / candyd-ctl
app/         SwiftUI 菜单栏 App（SwiftPM 工程，Xcode 可直接打开 Package.swift）
packaging/   LaunchDaemon plist、pkg 安装脚本
scripts/     构建、打包、卸载脚本
docs/        技术方案
```

## 构建

依赖：

- Go 1.22+（建议 1.25.x 以上，包含标准库安全修复）
- Xcode 15+ / Swift 5.9+（构建 macOS 13+ 的界面）

```bash
export PATH="$HOME/sdk/go1.27.4/bin:$PATH"   # 或任意 Go 安装路径
make core     # 生成 build/bin/{candy-mac-core,candyd,candyd-ctl}，arm64+amd64
make app      # 生成 build/CandyMac.app（ad-hoc 签名）
make pkg      # 生成 dist/CandyMac-<版本>-unsigned.pkg
make test     # Go 单元测试
```

`make app` 会把 `candyd` 和 launchd plist 放进 `CandyMac.app/Contents/Library/Helper/`，
App 内的“安装辅助程序”按钮会拷贝它们到系统目录并启动服务。

## 安装与使用

### 方式一：pkg

1. 双击 `dist/CandyMac-<版本>-unsigned.pkg` 安装（需要管理员密码）。
2. 安装包未签名/未公证，Gatekeeper 可能拦截安装器：右键 → 打开，或在
   “系统设置 → 隐私与安全性”选择“仍要打开”。**不要关闭 Gatekeeper**。
3. 打开 candy（菜单栏图标），在“配置”里填写 cacao 地址与用户名：

   - 服务器地址：`wss://canets.org`
   - 用户名 / 网络名：对应 `wss://canets.org/<用户名>[/<网络名>]`
   - 网络密码：与 cacao 侧一致

4. 回到“连接”页点击“连接”；首次使用若提示辅助程序未运行，按引导安装并授权。

### 方式二：应用内安装辅助程序

只把 `CandyMac.app` 拖进“应用程序”后首次打开，App 会提示安装辅助程序，点击后弹出一次
管理员授权，完成同样的安装流程。

### 卸载

- App 内：设置 → 辅助程序 → 卸载辅助程序（会停止服务并删除 `/Library` 下的文件）。
- 命令行：`sudo ./scripts/uninstall.sh`；加 `--all` 同时删除应用与运行状态。

## 排障

```bash
# 守护进程状态与日志
sudo launchctl print system/com.rock339.candy.helper
tail -f /Library/Logs/CandyMac/app.log

# 直接查询守护进程（不依赖界面）
sudo ./build/bin/candyd-ctl -method status
sudo ./build/bin/candyd-ctl -method logs.subscribe -follow

# 只跑核心、不装服务（需要 root 创建 utun）
sudo ./build/bin/candy-mac-core -w ws://127.0.0.1:8080/user -p password --debug
```

路由表可用 `netstat -rn -f inet` 查看；utun 接口随进程退出自动销毁，正常情况下不会残留路由。

## 控制协议

Unix socket：`/var/run/com.rock339.candy.helper.sock`，逐行 JSON：

```json
{"id":1,"method":"status"}
{"id":2,"method":"connect","params":{"profile":{...}}}
```

事件以 `{"event":"state|stats|routes|tunnel|log","data":...}` 推送。命令表：

| method | 说明 |
| --- | --- |
| `status` | 状态机、隧道地址、接口、对端、流量、路由 |
| `connect` / `disconnect` | 建立/停止会话，密码只存在内存 |
| `logs.subscribe` / `logs.since` | 订阅或拉取日志 |
| `peers` | 对端列表（地址、握手状态、RTT、UDP 端点） |
| `diagnose` | 状态 + 打码后的配置 + 最近日志 |
| `uninstall` | 停止服务并删除辅助程序 |

## 已知限制

- 未签名、未公证；正式分发前需要 Developer ID 与 `notarytool`。
- 不做全流量代理、不改 DNS，只处理 candy 虚拟网段；IPv4 only。
- 单会话：一台机器同时只有一条活动隧道。
- 守护进程只允许 root、当前控制台用户或 admin 组成员连接；多用户快速切换时以 `/dev/console` 属主为准。
- 未做运行验证：utun、路由、打洞、休眠唤醒等需要在一台真实 Mac 上按上面的排障步骤复核。

## 许可证

[GPL-3.0](LICENSE)。Candy 协议与产品构思归 candy / cacao 原作者所有。
