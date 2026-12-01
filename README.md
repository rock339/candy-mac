# candy-mac

macOS 上的 candy 组网客户端。协议核心复用 [candy-go](https://github.com/rock339/candy-go) 0.2.1，
隧道通过 root 守护进程创建 utun，界面是菜单栏 App。

本仓库仍在开发中，当前进度见 [docs/PLAN.md](docs/PLAN.md)。

## 目录

```
core/        candy-go 0.2.1 快照 + darwin 适配 + 守护进程
app/         SwiftUI 菜单栏 App（P3）
packaging/   LaunchDaemon plist、pkg 脚本（P4）
scripts/     构建、安装、打包脚本
docs/        方案与说明
```

## 构建核心

需要 Go 1.22+（建议 1.25.x 以上工具链）。

```bash
make core          # 生成 build/bin/{arm64,amd64}/candyd
```

开发阶段可直接用命令行验证协议（需要 root 创建 utun）：

```bash
sudo ./build/bin/arm64/candy-mac-core -w ws://127.0.0.1:8080/user -p password
```

状态目录默认 `/Library/Application Support/candy-mac/state`，可用 `CANDY_STATE_DIR` 覆盖。

## 许可证

[GPL-3.0](LICENSE)。协议与产品构思来自 candy / cacao 原作者。
