# MyDouyin iOS（`ios/`）

这是把仓库里的 **Android TV 版**（`tv/android/`）移植到 iOS 的版本。

## 架构（与 Android 版一致）

Android 版是「瘦客户端」：

```
Kotlin/Compose UI  ──HTTP /api/v1 + WS──▶  内嵌 Go 核心 (libmydouyin_core.so)
        │                                          │
   Media3 / ExoPlayer                        抖音/红果/B站/... 协议 + 代理 + 历史
```

iOS 版完全沿用这个边界，只替换平台层：

```
SwiftUI  ──URLSession /api/v1 + URLSessionWebSocket──▶  内嵌 Go 核心 (libmydouyin_core.a)
   │                                                        │
 AVPlayer / AVKit                                     同一套 internal/core
```

- 七个模式（抖音、红果、TikTok、B站、YouTube、人人视频、MyTV）全部由 Go 核心提供，iOS 端只负责展示和交互。
- 所有网络请求都指向本机 loopback，带 `Authorization: Bearer <token>`，与 Android 的 `CoreClient.kt` 一站对应。
- 播放直接用系统 `AVPlayer`（对应 macOS 桌面版的 AVFoundation 路线），HLS 原生支持；DASH/分轨由核心代理成可播放流。

## 目录

```
ios/
├── MyDouyinTV/
│   ├── Package.swift              # 可单元测试的逻辑模块
│   ├── project.yml                # XcodeGen 项目定义
│   ├── Resources/Info.plist
│   └── Sources/
│       ├── MyDouyinTVApp.swift    # @main
│       ├── Core/                  # 数据模型 + HTTP 客户端 + 内核桥 + 事件流
│       │   ├── Models.swift       # 对应 Android core/Models.kt
│       │   ├── CoreClient.swift   # 对应 Android core/CoreClient.kt
│       │   ├── CoreRuntime.swift  # 对应 Android core/CoreRuntime.kt + CoreBridge.kt
│       │   ├── CoreEvents.swift   # 对应 Android core/Events.kt
│       ├── App/AppState.swift     # 对应 Android ui/AppViewModel.kt
│       └── UI/                    # SwiftUI 视图，对应 Android ui/
│           ├── Theme.swift
│           ├── AppRootView.swift
│           ├── Navigation.swift
│           ├── FeedView.swift
│           ├── DetailView.swift
│           ├── PlayerView.swift   # AVPlayer + 弹幕 + 进度上报
│           └── SecondaryViews.swift
├── build-ios-core.sh              # Go -> libmydouyin_core.a (device + simulator)
└── build-ios-app.sh               # 一键：内核 + XcodeGen + xcodebuild
```

## 构建

需要 macOS + Xcode + Go 1.27+ + XcodeGen：

```bash
brew install xcodegen
bash ios/build-ios-app.sh
```

只构建内核：

```bash
bash ios/build-ios-core.sh
# 输出 ios/MyDouyinTV/build/libmydouyin_core.a (device)
#      ios/MyDouyinTV/build/libmydouyin_core_sim.a (simulator)
```

内核入口在 `cmd/tvcore/ios.go`，导出三个 C 函数给 Swift：

- `MyDouyinStartCore(dataDir, cacheDir, configJSON) -> char*`（返回 `CoreEndpoint` JSON）
- `MyDouyinStopCore()`
- `MyDouyinTrimMemory()`

Android 版对应的是 JNI 的 `CoreBridge_startCore/stopCore/trimMemory`，两者都调用同一个 `internal/core.Start()`。

### 内核编译路径（为什么改了几个 build tag）

`GOOS=ios` 在 Go 里隐含 `darwin` tag，桌面 macOS 的 AVFoundation 实现（依赖 `github.com/egoist/mygo/ui`）会被一起编译进来，而 iOS 静态库用不到这些桌面 GUI 符号。因此把桌面实现标记为 `darwin && !ios`，让 iOS 走与 Android 相同的「瘦核心」路径：

| 文件 | 改动 |
| --- | --- |
| `internal/media/{avf,live,layer,loudness,music,pixels,subtitle_audio,subtitle_range,warm}_darwin.go` | 新增 `//go:build darwin && !ios` |
| `internal/media/platform_other.go` | `android \|\| ios \|\| …`（提供 HEVC/AV1 能力与 live 分片常量） |
| `internal/media/subtitle_audio_other.go` | 同上 |
| `internal/media/subtitle_live.go` | `(darwin && !ios) \|\| windows \|\| (linux && !android)` |
| `internal/netproxy/proxy_darwin.go` | 新增 `//go:build darwin && !ios`（避免 iOS 调 `scutil`） |
| `internal/netproxy/proxy_other.go` | `(!darwin \|\| ios) && !windows` |

桌面 macOS 构建不受影响：`darwin && !ios` 在 `GOOS=darwin` 时为真。

## 功能对照

| 功能 | Android TV | iOS |
| --- | --- | --- |
| 七模式切换 | ✅ | ✅ 顶栏胶囊 |
| 频道 / Feed / 详情 / 搜索 / 历史 | ✅ | ✅ |
| 原生播放器 | Media3 | AVPlayer / AVKit |
| 清晰度 / 倍速 / 选集 | ✅ | ✅ 清晰度/选集；倍速用 AVPlayer.rate |
| 弹幕 | ✅ | ✅ 叠加层 + 分段拉取 |
| 字幕 | ✅ | ✅ AVPlayer 字幕轨选择 |
| 点赞/收藏/关注 | ✅ | ✅ |
| 扫码登录 / 会话 | ✅ | ✅ 二维码轮询 |
| 观看历史 / 进度上报 | ✅ | ✅ 每 2 秒 |
| 客厅伴侣 / 配对 | ✅ | ✅ |
| 手机遥控器事件 | ✅ | ✅ WebSocket 事件流 |
| 反向桥（webview.eval） | Android WebView | 待补（可用 WKWebView 按同一协议实现） |
| 设置 | ✅ | ✅ |

## 与 Android 版的关键差异

1. **内核加载方式**：Android 用 `System.loadLibrary("mydouyin_core")` 加载 `.so`；iOS 用静态链接 `libmydouyin_core.a` + `@_silgen_name` 声明 C 符号。
2. **播放器**：Android 用 Media3 ExoPlayer（支持 DASH/FMP4）；iOS 用 AVPlayer，DASH 需要核心侧转成 HLS/MP4（与 macOS 桌面版相同的处理方式）。
3. **反向桥**：Android 的 `NativeReverseBridge` 用 WebView 执行签名脚本；iOS 版目前用核心内置签名，复杂站点（YouTube PoToken）可后续用 WKWebView 补上同一 `webview.eval` 协议。
4. **TvOS**：本项目是 iOS（iPhone/iPad）。如需 Apple TV，把 `project.yml` 的 platform 改为 tvOS，并把 SwiftUI 视图的 `.frame(width: 210)` 侧栏按 tvOS 10-foot UI 放大即可；核心与 API 层无需改动。
