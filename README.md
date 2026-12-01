<div align="center">

<img src="poster/FanControl_Poster.png" alt="FanControl" width="480"/>

# FanControl for macOS

**纯原生 macOS 风扇控制工具 — Swift + AppKit，零第三方依赖**

[![macOS](https://img.shields.io/badge/macOS-12.0+-black)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.7-orange)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/badge/Release-v2.0.2-green)](#)

[English](#features) | [中文](#功能特性)

</div>

---

## 功能特性

- **三种风扇模式**：系统自动 / 性能全速 / 手动控制
- **无级调速**：0–100% 平滑转速滑块，实时生效
- **温度监控**：30+ 温度传感器（CPU、GPU、主板、电源等）实时读取，基于 SMC 直读，无需额外驱动
- **中英双语**：跟随系统语言自动切换（简体中文 / English）
- **明暗适配**：完整支持 macOS 浅色 / 深色外观

## 系统要求

- macOS 12.0 Monterey 或更高版本
- Apple Silicon 或 Intel Mac

## 构建方式

### 方式一：命令行脚本（推荐）

```bash
./build.sh          # 构建并打包 FanControl.app
./build.sh simulate # 仅模拟构建流程（不生成产物）
```

产物输出至 `build/release/FanControl.app`。

### 方式二：Xcode

```bash
open FanControl.xcodeproj
```

在 Xcode 中直接 ⌘B 构建或 ⌘R 运行。

## 项目结构

```
├── Source/               # Swift 源码
│   ├── main.swift        # 应用入口
│   ├── MainViewController.swift  # 主界面
│   ├── FanCardView.swift # 风扇控制卡片
│   ├── SMCBridge.swift   # SMC 传感器桥接
│   └── ...
├── Resources/            # 资源文件（图标、本地化）
├── poster/               # 宣传物料
└── build.sh              # 纯原生构建脚本
```

## 使用说明

1. 首次运行后，从菜单栏或启动台打开 FanControl
2. 选择风扇控制模式（推荐先了解各模式含义）：
   - **系统**：交还 macOS 官方温控策略
   - **性能**：风扇全速运转，适合高负载场景
   - **手动**：拖动滑块自定义 0–100% 转速
3. 调整转速后请留意机器温度变化

> ⚠️ **注意**：手动模式会绕过系统温控策略，请合理设置转速，避免过热。因使用本软件导致的硬件问题由使用者自行承担。

## 许可证

[MIT](LICENSE) © 2026 Wang Lin

<div align="center">

如果这个项目对你有帮助，欢迎点一个 ⭐ Star

</div>
