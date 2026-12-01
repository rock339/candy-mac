# candy-mac 技术方案

> 状态：方案待确认，尚未开始实现，也未做任何实机/模拟器测试。
> 协议基线：[candy-go](https://github.com/rock339/candy-go) 0.2.1；服务端：[cacao-go](https://github.com/rock339/cacao-go)。
> 参考项目：[OpenSurge-for-Mac](https://github.com/YTwsy/OpenSurge-for-Mac)（只借鉴进程形态与分发经验，不借鉴其网关/DHCP/PF 部分）。

## 0. 结论摘要

| 决策点 | 选择 | 一句话理由 |
| --- | --- | --- |
| 隧道落地 | **特权守护进程 + utun**（v1）；Network Extension 作为 v2 备选 | candy 只承载虚拟网段，不需要 NE 的全隧道/DNS/按需连接能力；NE 需要付费账号与 entitlement，会卡住开发 |
| 协议核心 | **复用 candy-go 0.2.1（Go）**，新增一个 darwin TUN 设备实现 | 平台耦合只有 `device_linux.go` 一个文件，其余全是可移植 Go；Swift 重写等于重做协议 |
| 界面形态 | **菜单栏常驻 + 主窗口（三页）+ 设置窗口** | macOS 网络工具的主流形态；与 candy-android 的信息结构保持一致，但按 macOS 交互重做 |
| 签名分发 | 开发态 ad-hoc 自签；正式态 Developer ID + 公证 + 签名 pkg | 开发不需要付费账号；正式分发走官网 DMG/PKG，避开 App Store 与 GPLv3 的冲突 |
| 阶段划分 | P0 骨架 → P1 核心端口 → P2 守护进程/控制面 → P3 UI → P4 打包分发 → P5（可选）NE | 每个阶段都能独立验收，避免一次性交付黑盒 |

## 1. 目标与范围

### 1.1 目标

1. 在 macOS 上运行 candy 客户端，与现有 cacao 服务端逐字节互通：WebSocket 认证、VMAC、DHCP 地址下发、STUN/UDP 打洞、AES-256-GCM P2P、MULTI/JOIN 中继、服务端系统路由下发。
2. 一个原生 macOS App：菜单栏常驻、可多套配置、可看状态与诊断、可开机自启。
3. 最终形态是一个可安装、可卸载、可升级的 `.pkg`/`.dmg`，而不是只能从终端 `sudo` 跑的脚本。

### 1.2 非目标（v1 明确不做）

- **不做全流量代理**：不接管默认路由、不改系统 DNS、不做 HTTP/HTTPS 系统代理。candy 是覆盖网络，只走虚拟网段（与 candy-android 的定位一致）。
- **不做 App Store 分发**（GPLv3 与 App Store 条款冲突，且 NE 形态才能进商店）。
- **不做 IPv6 隧道**：candy 协议本身是 IPv4，utun 也只处理 `AF_INET`。
- **不做多用户同时在线**：一台 Mac 同时只有一个活动配置、一条隧道。

### 1.3 借鉴 OpenSurge-for-Mac 的部分

| 借鉴 | 不借鉴 |
| --- | --- |
| 菜单栏 App + root helper 的进程分层 | 它的网关定位（DHCP/DNS/PF 接管、下游设备代理） |
| LaunchDaemon/卸载脚本/升级时先停服务的思路 | 内置 mihomo、dnsmasq 等第三方二进制 |
| 未签名包的 Gatekeeper 说明写法 | 它的 sudoers 窄规则方案（我们用 launchd 常驻守护进程，不依赖 sudo 提权） |

## 2. 关键决策一：隧道怎么落地

### 2.1 背景：candy 对隧道的真实需求

candy 客户端只做三件事：把虚拟网段（例如 `192.168.202.0/24`）的报文从内核 TUN 取出来、封装后发给 peer、把回包写回 TUN。服务端下发的“系统路由”也只在同一虚拟网段内。它**不接管公网流量，也不改 DNS**。

这决定了：谁提供 TUN、谁能改路由表，是唯一硬性要求；NE 的“系统级 VPN、按需连接、DNS 配置”能力对 candy 基本用不上。

### 2.2 方案 A：Network Extension（NEPacketTunnelProvider）

形态：主 App + 一个 System Extension，扩展内实现 `NEPacketTunnelProvider`，由系统创建 utun 并把报文交给扩展；VPN 出现在系统“登录项与扩展 / VPN”里。

硬性门槛：

1. **付费 Apple Developer Program（$99/年）**。NE 需要的 `com.apple.developer.networking.networkextension`（`packet-tunnel-provider`）只能由付费团队签名，免费 Apple ID 无法生成包含该 entitlement 的描述文件——也就是说**开发阶段就卡住**，不存在“本地免费先跑通”的路径。
2. 需要为 App、Extension 分别配置 App ID、entitlement、Provisioning Profile。
3. System Extension 首次运行要用户到系统设置里批准，卸载/升级流程也更绕。
4. 调试成本高：扩展崩溃只会表现为“VPN 断开”，要配合 `systemextensionsctl`、`log stream --predicate` 排查。
5. 核心必须跑在扩展进程里：Go 只能用 `-buildmode=c-archive` 编成静态库再被扩展链接（引入 cgo 与 Go runtime 进扩展），或者用 Swift 重写协议。

优点：系统原生体验、无需 root、无安装 pkg、支持按需连接与系统级状态展示、可进 App Store（但 GPL 冲突）。

### 2.3 方案 B：特权守护进程 + utun

形态：一个 root 权限的 LaunchDaemon（Go 二进制）自己创建并配置 `utunN`，一个普通用户权限的菜单栏 App 通过本地 socket 控制它。

关键事实：

- macOS 上通过 `PF_SYSTEM / SYSPROTO_CONTROL` + `com.apple.net.utlsocket` 创建 utun、用 ioctl 配地址/MTU、改路由表，**都要求 root**；这与 Linux 上需要 `CAP_NET_ADMIN` 是同一类要求。
- 不需要任何特殊 entitlement，普通 Developer ID 或 ad-hoc 自签即可运行；开发阶段无需付费账号。
- 守护进程用 launchd 管理，可 `KeepAlive` 自恢复；不依赖 sudo，也不写 sudoers。

代价：

- 必须做**权限分离与控制面**：root 守护进程只暴露一个很窄的 RPC（连接/断开/状态/日志），不能变成“任意命令以 root 执行”的后门。
- 安装需要管理员权限（pkg 安装或一次性脚本），卸载要能清干净（守护进程、plist、路由、状态文件）。
- 没有系统级 VPN 标识，用户感知靠菜单栏图标与通知。
- 正式分发仍需 Developer ID 签名 + 公证，否则 Gatekeeper 会拦（但这不阻塞开发）。

### 2.4 对比

| 维度 | A. Network Extension | B. 特权守护进程 + utun |
| --- | --- | --- |
| 开发门槛 | 需付费账号 + entitlement + 描述文件 | 无，ad-hoc 自签可跑 |
| root 权限 | 不需要 | 需要（守护进程） |
| 系统集成 | 原生 VPN 入口、按需连接、系统状态 | 菜单栏图标 + 通知 |
| 安装体验 | 装 App 后在设置里批准扩展 | 装 pkg（一次管理员授权） |
| DNS/全隧道能力 | 原生支持 | 需自行实现（v1 不需要） |
| 调试 | 扩展进程间接、日志分散 | 直接 `log stream` / 守护进程日志 |
| 与 candy 需求的匹配度 | 能力过剩 | 完全匹配（只要 utun + 网段路由） |
| 协议核心形态 | Go 静态库（cgo）或 Swift 重写 | 原生 Go 二进制，零改造 |
| GPLv3 分发 | 商店有冲突，仍需直发 | 直发 DMG/PKG，无冲突 |
| 工作量 | 大（双 target、entitlement、扩展调试） | 小（核心只加一个设备文件） |

### 2.5 决策

**v1 采用方案 B。** 约束条件是：核心代码必须与进程形态解耦——Go 核心既能作为 CLI（`sudo` 直跑，便于最早验证协议）也能被守护进程引用；将来若要转 NE，可以把同一份核心编成静态库塞进扩展，UI 层再包一层。这样 B→A 不是重写，而是换壳。

如果后续明确需要“系统 VPN 入口/按需连接/上架”，再启动 P5，代价是付费账号 + 扩展工程 + 核心改静态库。

## 3. 关键决策二：协议核心怎么复用

### 3.1 现状勘察结论

candy-go 0.2.1 的代码结构：

```
internal/websocket   控制连接、认证、MULTI/JOIN、relay
internal/peer        UDP 打洞、STUN、AES-GCM、路由表
internal/tun         TUN 抽象 + 系统路由（唯一平台相关处）
internal/client      组装以上模块
internal/core        报文编解码、IP 工具
internal/config      配置解析
internal/utils       日志、持久化、随机数、主机名
cmd/candy            CLI + 重连退避 supervisor
```

- **平台耦合只有 `internal/tun/device_linux.go`**（`//go:build linux`），全仓库唯一使用 `golang.org/x/sys/unix` 的文件。其余代码在 darwin 上可直接编译。
- 服务端 `cacao-go` 对客户端上报的 OS 字段只做展示（`candy::<os>::<version>::<hostname>`），不校验取值，所以 macOS 上报 `darwin` 不会影响互通。
- candy-android 已经验证过“快照 + 平台适配层”这条路可行；mac 侧改动量比 Android 更小（不需要 socket protect、不需要 VpnService 描述符热切换）。

### 3.2 方案 1：Go 核心（推荐）

以 candy-go 0.2.1 快照为基线，新增/修改：

| 文件 | 改动 |
| --- | --- |
| `internal/tun/device_darwin.go`（新增） | utun 创建/读写/关闭；ioctl 配地址、掩码、MTU、UP；路由新增/删除 |
| `internal/tun/tun.go` | 仅把 `addSystemRoute` 的调用语义保持为“平台实现”，不改逻辑 |
| `internal/utils/storage.go` | 存储根目录从写死的 `/var/lib/candy` 改为可注入（守护进程用 `/Library/Application Support/candy-mac/state`） |
| `internal/websocket/client.go` | `clientOS` 由常量改为 `runtime.GOOS`（或注入 hook），上报 `darwin` |
| `internal/peer/stats.go`、`internal/client/stats.go`（新增） | 暴露 peers/connected/relay/traffic 计数给控制面（candy-go 原版没有，Android 分支已加过，可对齐） |
| `cmd/candyd`（新增） | 守护进程：配置加载、supervisor（复用 CLI 的指数退避与地址持久化）、控制 socket、日志转发 |
| `cmd/candy-mac-core`（新增，P1 用） | 纯 CLI 入口，`sudo` 直跑，用于最早验证协议，不依赖 UI |

darwin 设备实现要点（实现阶段的硬骨头，先写清楚避免踩坑）：

1. **utun 报文带 4 字节地址族头**：`read` 得到的是 `AF_INET(大端 4 字节) + IPv4 包`，`write` 也要补回这 4 字节。Android/Linux 的实现没有这个头，必须单独处理。
2. **名字由内核决定**：utun 依次分配 `utun0..utunN`，配置里的 `-n` 后缀在 macOS 上无法生效，只用于状态展示与持久化键。
3. **路由语义**：Linux 用 netlink 同时写 `RTA_DST/RTA_GATEWAY/RTA_OIF`；macOS 上 candy 的下一跳已经封在隧道包里，内核只需要把网段交给 utun，因此用 `route -n add -net <dst> -netmask <mask> -interface utunN`（`/32` 用 `-host`）。遇到 “File exists” 视为成功（与 Linux EEXIST 处理一致）。
4. **清理**：守护进程启动时与退出时都要删除自己加过的路由；崩溃后残留路由会导致下次启动失败或流量黑洞。
5. **不要动默认路由**：只加虚拟网段与 server 下发的路由，避免与 Clash/Surge/WireGuard 等共存工具抢路由。

### 3.3 方案 2：Swift 重写协议

需要重新实现：WebSocket 帧与保活、SHA-256 认证哈希、VMAC、DHCP 交互、STUN 探测、UDP 打洞、AES-256-GCM、MULTI/JOIN、路由/中继状态机、大包缓冲（0.2.1 刚修过 MTU 相关的收包缓冲 bug）。风险：

- 逐字节兼容靠人肉对照，最容易被“小包通、大包不通”“打洞偶发失败”这类问题拖住；
- 现成的 Go 测试（协议、DHCP、TLS、打洞、大包）全部作废；
- 与 candy-go/candy-android 形成第三份实现，后续协议变更要改三处。

只有在“必须纯 Swift、不能带 Go runtime”的极端约束下才值得。

### 3.4 决策

**方案 1，复用 Go 核心。** 这也让 mac 与 android 共享同一套协议演进（都以 candy-go 版本号对齐），并且 P5 转 NE 时核心不变。

## 4. 进程与权限架构

```
┌──────────────────────────────┐
│ CandyMac.app（用户权限）      │
│ SwiftUI 菜单栏 + 主窗口       │
│ Keychain 存密码、profiles.json│
└──────────────┬───────────────┘
               │ Unix Domain Socket（NDJSON 请求/事件）
               │ /var/run/com.rock339.candy.helper.sock
               │ 守护进程校验 peer 凭据（uid/控制台用户）
┌──────────────▼───────────────┐
│ com.rock339.candy.helper     │  ← launchd（root，KeepAlive）
│ Go 守护进程 candyd            │
│  ├─ 配置/状态机/重连 supervisor│
│  ├─ candy-go 核心（0.2.1）     │
│  ├─ utunN 创建与路由维护       │
│  └─ 日志（os_log + 文件轮转）  │
└──────────────┬───────────────┘
               │ WebSocket(ws/wss) + UDP(STUN/P2P)
        ┌──────▼──────┐
        │ cacao 服务端 │
        └─────────────┘
```

### 4.1 控制协议

- 传输：Unix Domain Socket，权限 `0666` + 守护进程侧用 `LOCAL_PEERCRED`（xucred）校验调用方 uid ∈ {root, 当前控制台用户}；P4 再加代码签名校验（签名标识 + Team ID）。
- 编码：NDJSON，一行一个 JSON，带 `id` 做请求/响应配对；事件走 `{"event": ...}`。
- 命令面（刻意做窄）：
  - `status`：状态机、版本、pid、uptime、隧道 CIDR、接口名、路由列表、peers、relay 标记、rx/tx；
  - `connect` / `disconnect`：参数只有一份 profile（含密码，仅内存保存）；
  - `logs.subscribe` / `logs.since`：日志流；
  - `diagnose`：一次性导出配置摘要（密码打码）、路由、最近错误；
  - `uninstall`（仅 UI 显式调用）：停服务、删 plist、删二进制、清路由。
- **不提供**：任意命令执行、任意文件读写、任意路径传参。

### 4.2 凭据与配置

| 数据 | 位置 | 权限 |
| --- | --- | --- |
| 非敏感配置（地址、MTU、STUN、发现间隔等） | `~/Library/Application Support/CandyMac/profiles.json` | 用户 |
| 密码 | 登录钥匙串（`kSecClassGenericPassword`，service=`com.rock339.candy-mac`） | 用户 |
| 运行态/持久化（地址、vmac） | `/Library/Application Support/candy-mac/state/` | root 0700 |
| 日志 | `~/Library/Logs/CandyMac/` + `os_log` | 用户 |

密码只在“连接”时通过本地 socket 传给守护进程，守护进程只在内存持有，不落盘。

### 4.3 生命周期

- 安装：pkg 写入 `/Library/PrivilegedHelperTools/com.rock339.candy.helper`、`/Library/LaunchDaemons/com.rock339.candy.helper.plist`，`postinstall` 执行 `launchctl bootstrap system ...`。
- 启动：`RunAtLoad=false`、`KeepAlive=true`，空闲时零连接零轮询（除 1s 心跳外无开销）。
- 崩溃：launchd 拉起；启动时先清理残留路由与旧 utun。
- 休眠/唤醒：macOS 睡眠会断开 WebSocket/UDP。v1 依靠 supervisor 的退避重连（1s→30s）恢复；P2 增加网络变化监听（路由 socket 的地址变化事件）触发立即重连，避免等心跳超时。
- 卸载：UI 里“卸载辅助程序” → RPC → 停服务、删文件、删路由；pkg 也提供 `uninstall` 脚本。

## 5. 界面形态

### 5.1 结构

- `LSUIElement = true`（不进 Dock，只驻菜单栏）。
- **菜单栏**：`MenuBarExtra`（macOS 13+）弹窗，显示状态圆点、当前配置名、隧道地址、peers/relay、上/下行速率，以及“连接/断开”“打开主窗口”“退出”。
- **主窗口**：三个标签页
  1. **连接**：大状态卡（状态机文案 + 隧道地址 + 接口名 + 实时速率曲线/数字）、连接按钮、当前配置切换。
  2. **配置**：配置列表 + 编辑器（名称、`ws://`/`wss://` 地址、用户名/网络名拼接、密码、MTU、STUN、发现间隔、中继开销、连接数、静态 TUN、自定义 CA、调试日志）。表单校验在本地完成（CIDR、URL scheme、端口范围），错误就地提示。
  3. **诊断**：隧道地址、接口名、系统路由表（dst/prefix/nexthop）、peers 明细、实时日志（等宽字体、级别着色、可复制诊断包）。
- **设置窗口**（Cmd+,）：开机启动（`SMAppService.mainApp`）、启动后自动连接、关闭窗口时驻留菜单栏、日志级别、辅助程序状态与卸载。

### 5.2 首次运行引导

1. 检测守护进程是否在线；
2. 不在线 → 显示“安装辅助程序”页（说明为什么需要 root、安装后会新增哪些文件、如何卸载），点击后引导安装 pkg；
3. 安装完成 → 进入配置页添加第一条 cacao 配置；
4. 连接成功后在菜单栏给出一次系统通知（可选）。

### 5.3 视觉

沿用 candy-android 的信息优先级（状态优先、配置次之、诊断最后），但按 macOS 做原生实现：系统材质、SF Symbols、系统字体与深浅色自动适配；不使用参考项目的图标/素材/命名。

## 6. macOS 实现细节清单

| 主题 | 做法 |
| --- | --- |
| utun 创建 | `socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL)` + `ctl_info{com.apple.net.utlsocket}` + `bind(sockaddr_ctl, sc_unit=0)`，内核分配 `utunN` |
| 报文格式 | 每包前置/剥离 4 字节 `AF_INET` 头；读写用非阻塞 + poll（与 linux 实现同构） |
| 地址/掩码/MTU | `SIOCAIFADDR`（含 netmask）、`SIOCSIFMTU`、`SIOCSIFFLAGS`（`IFF_UP|IFF_RUNNING`） |
| 路由 | `route -n add -net <dst>/<prefix> -interface utunN`；启动/退出清理；EEXIST 视为成功；最多 4096 条（沿用现有上限） |
| 本地 IPv4 | peer 模块在 darwin 上可直接用 `net.Interfaces` 自动探测，无需像 Android 那样从 Kotlin 注入 |
| 网络切换/唤醒 | P2 加路由 socket 监听（`RTM_IFINFO`/`RTM_NEWADDR`），变化即触发重连；否则退化为 supervisor 退避 |
| 日志 | 守护进程写 `os_log`（subsystem `com.rock339.candy-mac`）+ 文件轮转；UI 通过 RPC 订阅，不直接读文件 |
| 与其它 VPN 共存 | 只加自己网段的链路路由，不抢默认路由；启动时检测同名网段冲突并给出明确错误 |
| 沙箱 | App 不开沙箱（否则 UDS 与 Keychain 访问更复杂）；守护进程本身不沙箱、仅暴露窄 RPC |
| 依赖 | Go 1.22+（建议 1.25.x 工具链），`CGO_ENABLED=0`，`lipo` 合并 arm64+amd64 成通用二进制 |

## 7. 签名与分发

### 7.1 开发态（现在就能做，不需要付费账号）

- App 与守护进程都 ad-hoc 签名（`codesign -s -`），或本地开发证书；
- 用脚本 `scripts/dev-install.sh`：拷贝守护进程到 `/usr/local/libexec/`、写 LaunchDaemon plist、`sudo launchctl bootstrap`；
- 直接 `sudo ./candy-mac-core -w ws://127.0.0.1:8080/user -p pass` 验证协议，不依赖 UI。

### 7.2 正式态

1. 证书：Developer ID Application（App + 守护进程）、Developer ID Installer（pkg）。
2. 构建：`--options runtime` 启用 Hardened Runtime；Go 二进制不需要额外 entitlement。
3. 公证：`xcrun notarytool submit` 分别提交 App zip 与 pkg，成功后 `xcrun stapler staple`。
4. 安装布局：

```
/Applications/CandyMac.app
/Library/PrivilegedHelperTools/com.rock339.candy.helper
/Library/LaunchDaemons/com.rock339.candy.helper.plist
/Library/Application Support/candy-mac/state/…
```

5. 分发渠道：官网/GitHub Release 提供 `CandyMac-<ver>-<arch>.pkg`（或 DMG 内含 pkg），README 写清未签名版本的 Gatekeeper 处理方式（系统设置 → 隐私与安全性 → 仍要打开），**不指导用户关闭 Gatekeeper**。
6. 许可证：仓库已是 GPL-3.0，直发二进制需同时提供对应源码（GitHub 仓库即可满足），不走 App Store。

### 7.3 升级

- pkg 升级前先 `launchctl bootout` 停守护进程，卸载旧 plist，装新文件，再 bootstrap；
- 保留 `state/`（地址、vmac）与用户配置，不覆盖；
- App 内“关于”显示核心版本（candy-go 0.2.1）与 UI 版本，便于对账。

## 8. 目录结构

```
candy-mac/
├── app/                          # SwiftUI 菜单栏 App（Xcode 工程）
│   └── CandyMac/
│       ├── App/                  # 入口、MenuBarExtra、窗口
│       ├── Features/             # Overview / Profiles / Diagnostics / Settings / InstallGuide
│       ├── Control/              # UDS 客户端、状态模型
│       └── Resources/
├── core/                         # candy-go 0.2.1 快照 + darwin 适配
│   ├── internal/…
│   ├── cmd/candy-mac-core/       # P1 CLI
│   ├── cmd/candyd/               # 守护进程
│   └── go.mod
├── packaging/                    # LaunchDaemon plist、pkg 脚本、卸载脚本
├── scripts/                      # build-core.sh / dev-install.sh / notarize.sh
├── docs/                         # 本方案、架构说明、排障
├── screenshots/
├── Makefile
└── README.md
```

## 9. 分阶段计划

| 阶段 | 内容 | 交付物 | 验收标准 |
| --- | --- | --- | --- |
| **P0 骨架** | 仓库初始化、目录、Makefile、Go 核心快照、README/License 对齐 | 可 `make core` 产出通用二进制（暂不含 darwin 设备） | 目录与构建脚本就位，核心能在 darwin 上编译通过 |
| **P1 核心端口** | `device_darwin.go`、存储路径注入、`clientOS`、Stats、`candy-mac-core` CLI | 可 `sudo` 直跑的命令行客户端 | 连上本地 cacao：认证成功、拿到 DHCP 地址、能 ping 通另一 peer、服务端下发路由后可达、断线可重连 |
| **P2 守护进程** | `candyd`、UDS 控制协议、状态机、日志、launchd plist、路由清理、网络变化监听 | 可被 launchd 管理的守护进程 + 一个最小调试客户端（`candyd-ctl`） | 无 UI 情况下可完成连接/断开/看状态/看日志；重启机器后服务自恢复；残留路由可清理 |
| **P3 UI** | 菜单栏 App、三页主窗口、设置、首次安装引导、Keychain | 可日常使用的 App | 全流程走 UI 完成：安装辅助程序 → 配配置 → 连接 → 看诊断 → 断开 → 开机自启 |
| **P4 打包分发** | 签名、公证、pkg、卸载脚本、升级脚本、Gatekeeper 文档 | 可分发的安装包 | 干净机器安装/卸载/升级各走通一次；公证通过 |
| **P5（可选）NE** | NEPacketTunnelProvider + System Extension，核心改静态库 | 系统 VPN 形态 | 仅在明确需要系统级 VPN/商店分发时启动 |

说明：本阶段只交付方案。P1 起的“验收标准”是后续实现阶段的检查项，当前不执行实机测试。

## 10. 风险与待确认问题

### 10.1 风险

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| utun 4 字节地址族头处理错误 | 表现为“连上了但一个包都不通” | P1 先用 CLI 抓包验证，再进 UI |
| 路由残留/冲突 | 断网、下次启动失败 | 启动与退出双向清理；冲突时明确报错而不是静默 |
| 睡眠/唤醒与网络切换 | 唤醒后假在线 | 网络变化监听 + 退避重连 + 状态机区分“连接中/在线/重连中” |
| root 守护进程被滥用 | 提权面 | 窄 RPC + peer 凭据校验 + P4 加签名校验 |
| 无付费账号 | 无法做 NE、无法正式签名 | v1 用方案 B；正式发布前再决定是否购买账号 |
| GPLv3 与分发 | 不能上 App Store | 直发 DMG/PKG，注明源码地址 |

### 10.2 待确认（按默认值可直接开工）

1. **最低系统版本**：建议 **macOS 13.0**（`MenuBarExtra`、`SMAppService` 都要求 13）。如需支持 12，菜单栏改 `NSStatusItem`、开机启动改 LaunchAgent。另：开发态（ad-hoc 签名）`SMAppService` 可能注册失败，P0–P3 用 LaunchAgent 验证开机启动，P4 正式签名后再切回 `SMAppService`。
2. **架构**：建议 Universal（arm64 + amd64）。若只考虑 Apple Silicon，可省一半构建矩阵。
3. **是否需要“全流量代理”**：v1 默认不做。如果要做，需要重新评估 NE（更合适）和不接管 DNS 的边界。
4. **分发渠道**：建议 GitHub Release + 官网 pkg；是否现在就购买付费开发者账号，决定 P4 是“可公证”还是“仅未签名包”。
5. **多用户 Mac**：v1 只允许控制台当前用户控制守护进程；如果要求多用户各自独立隧道，需要改成 per-user agent + 单一 root helper 的复杂模型（不建议）。

## 11. 附：配置项映射（candy-go → UI/守护进程）

| candy-go 参数 | UI 字段 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `--websocket` | 服务器地址（用户名/网络名分开填，拼成 `wss://host/<user>/<net>`） | 必填 | 支持 ws/wss |
| `--password` | 网络密码 | 空 | 存 Keychain |
| `--name` | 配置名 | 空 | macOS 上仅作状态键，不改 utun 名 |
| `--tun` | 静态隧道地址（CIDR） | 空（DHCP） | 留空则请求 DHCP |
| `--stun` | STUN 地址 | 空 | 关闭则走中继 |
| `--discovery` | 主动发现间隔（秒） | 0 | |
| `--route` | 中继开销 | 0 | 0 关闭 |
| `--connections` | WebSocket 连接数 | 1 | 1–8 |
| `--mtu` | MTU | 1400 | |
| `--insecure` / `--ca` | 跳过证书校验 / 自定义 CA | 关 / 空 | 自定义 CA 用文件选择器导入 |
| `--debug` | 调试日志 | 关 | |
| （无） | 开机启动、自动连接、菜单栏驻留 | 开/关/开 | UI 侧能力，不进核心配置 |
