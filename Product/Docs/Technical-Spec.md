# Drift iOS 技术实现 Spec

版本：1.0  
日期：2026-08-24  
目标：能够据此拆分研发任务并完成 MVP 验收  

## 1. 技术决策摘要

| 项目 | 决策 |
|---|---|
| 最低系统 | iOS 17.0 |
| UI | SwiftUI |
| 语言 | Swift 5.10+，开启严格并发检查 |
| 音频 | AVFoundation / AVAudioEngine |
| 数据 | SwiftData + UserDefaults（仅轻量设置） |
| 内购 | StoreKit 2，一次性非消耗型 IAP |
| 架构 | Feature-first + 单向状态更新 + actor 隔离服务 |
| 后端 | MVP 无后端 |
| 网络 | 仅 StoreKit 与用户主动打开的支持/条款链接 |
| 分析 | 默认关闭；若启用，使用匿名、无自由文本事件 |

## 2. 系统结构

```text
SwiftUI App
├── AppShell
│   ├── ListenFeature
│   ├── SoundsFeature
│   ├── StudioFeature
│   ├── SavedFeature
│   ├── PaywallFeature
│   └── SettingsFeature
├── Domain
│   ├── SoundDescriptor
│   ├── MixScene
│   ├── PlaybackState
│   ├── TimerState
│   └── EntitlementState
├── Services
│   ├── AudioEngineActor
│   ├── AudioSessionCoordinator
│   ├── NowPlayingCoordinator
│   ├── TimerCoordinator
│   ├── PurchaseService
│   ├── SceneRepository
│   └── AnalyticsClient
└── DSP
    ├── NoiseSourceNode
    ├── SpectralShaper
    ├── ParameterSmoother
    ├── StereoDecorator
    └── SafetyLimiter
```

### 2.1 依赖方向

- Feature 可以依赖 Domain 协议。
- Services 实现 Domain 协议，但不引用具体 View。
- DSP 不依赖 SwiftUI、StoreKit 或持久化。
- 音频 render callback 不访问 SwiftData、主线程对象或会分配内存的 API。
- UI 只观察可发送的值类型状态，不直接持有 AVAudioNode。

## 3. 目录建议

```text
DriftApp/
├── App/
├── Features/
│   ├── Onboarding/
│   ├── Listen/
│   ├── Sounds/
│   ├── Studio/
│   ├── Saved/
│   ├── Paywall/
│   └── Settings/
├── Domain/
├── Audio/
│   ├── Engine/
│   ├── DSP/
│   ├── Session/
│   └── Assets/
├── Persistence/
├── Purchases/
├── DesignSystem/
├── Resources/
│   ├── Audio/
│   ├── Licenses/
│   └── Localizable.xcstrings
├── DriftTests/
└── DriftUITests/
```

## 4. 音频引擎

## 4.1 Graph

```text
Procedural source A ─┐
Environment player B ├─> per-layer EQ/gain/pan ─> AVAudioMixerNode ─> master EQ ─> limiter ─> output
Environment player C ┘
```

实现建议：

- 一个长期存活的 `AVAudioEngine`。
- 每个实时噪音层使用 `AVAudioSourceNode`。
- 每个环境声层使用双 `AVAudioPlayerNode` 交叉调度，实现无缝循环。
- 每层接 `AVAudioUnitEQ`、`AVAudioMixerNode` 或自定义轻量 DSP。
- Master 端使用限幅器或动态处理单元，输出峰值不超过 -1 dBFS。
- Engine 初始化后保持 graph 稳定；替换音源时复用节点，减少后台重建失败。

## 4.2 采样规格

- 内部处理：48 kHz、Float32、non-interleaved。
- 优先跟随硬件输出采样率；DSP 系数必须根据实际 sample rate 计算。
- 颜色噪音由随机源实时生成，不存储为循环音频。
- DSP 随机源使用可复现的高质量 PRNG；测试使用固定 seed，生产每次会话使用随机 seed。
- Render block 禁止锁、日志、文件 IO、数组扩容和对象创建。

## 4.3 颜色噪音定义

所有定义以 100 Hz–10 kHz 区间的拟合斜率为自动化验收基线；20 Hz 以下和 Nyquist 附近不计入。

### White

- 功率谱密度近似平坦。
- 实现：均匀或高斯随机样本经 DC blocker 和增益归一化。
- 验收：频谱斜率 `0 ± 1 dB/octave`。

### Pink

- 目标功率谱密度与 `1/f` 成正比。
- 使用按 sample rate 设计的 IIR/FIR 频谱整形器，不硬编码只适用于 44.1 kHz 的网络系数。
- 验收：`-3 ± 0.75 dB/octave`，不出现窄带尖峰。

### Brown / Red

- 目标功率谱密度与 `1/f²` 成正比。
- 使用受控积分器生成，并在 20–30 Hz 附近增加高通/DC blocker，避免漂移和扬声器过载。
- 验收：`-6 ± 1 dB/octave`；长时间均值接近 0。

### Blue

- 目标功率谱密度与 `f` 成正比。
- 使用与 Pink 相反方向的频谱整形，并在高频端限制能量。
- 验收：`+3 ± 1 dB/octave`，输出响度与其他颜色感知匹配。

### Green

- Green Noise 没有统一行业标准。本产品定义为：Pink 基础上降低极低频和刺耳高频，轻微强调 250 Hz–2 kHz 的自然环境感。
- 曲线以版本化 JSON/Swift 常量发布，并在 App 的 About Noise Colors 页面解释。
- 不以“医学 Green Noise”或“标准 Green Noise”描述。

### Grey

- 目标是补偿典型人耳等响感知，使扫频主观响度更均衡。
- MVP 使用经过试听验证的简化等响修正预设，不宣称严格符合某一声学实验标准。
- 曲线定义与 Green 一样版本化。

## 4.4 参数系统

每个颜色噪音层支持：

- `tone`：-1（Deep）到 +1（Bright）。
- `warmth`：0 到 1，控制低中频宽带增益。
- `stereoWidth`：0 到 1。
- `gain`：线性内部值，UI 使用 dB 显示。
- `muted`：使用 80–150ms ramp，不直接跳为零。

所有参数从 UI 线程写入 lock-free snapshot 或原子值；render callback 读取后使用 sample ramp/smoothing。建议时间常数：

- Gain：50ms。
- EQ：80ms。
- 播放/暂停：250ms equal-power fade。
- Timer fade：1–20 分钟线性或感知曲线，使用 dB 域插值。

## 4.5 立体声

- White/Pink/Brown 默认使用相关但不完全相同的左右随机流，避免单声道集中感和完全不相关导致的不适。
- `stereoWidth = 0` 输出 mono sum；`1` 输出产品定义的最大宽度。
- 通过扬声器时限制极低频侧向差异，避免设备小扬声器失真。

## 4.6 环境声循环

资产母版要求：

- 优先使用 48 kHz 立体声现场录音；来源预览与处理后文件均登记 SHA-256。
- 上架资源使用 48 kHz / 160 kbps AAC-LC，从清单登记的原始 CC0 预览直接生成（不对旧 AAC 二次转码），并在实时渲染前于非音频线程解码为稳定 PCM 帧。
- 场所声打包时长至少 120 秒；自然声至少 55 秒；优先保留 60–240 秒的稳定实录段落。
- 无人声、可识别音乐、广播或未经授权的商标提示音。
- 打包实录综合响度位于 -22.1 至 -18.0 LUFS，True Peak 不高于 -2.0 dBTP；运行时再按场景频谱与立体声布局相对颜色噪音校准。

循环实现：

- `AmbientLoopPolicy` 按场景定义 `crossfadeFrames`，在尾部与头部做 equal-power 重叠，并在绕回时跳过已经听过的头部帧。
- 稳定纹理从避开尾部 overlap 的随机安全位置开始，包含明显起始语义的场景保留校准开头。
- 资源解码失败时使用同场景程序化故障回退；其他层继续，实时线程不执行文件 I/O。

## 4.7 输出安全

- 默认主音量设置为保守值，不自动读取或抬高系统音量。
- 首次使用耳机时显示一次非阻塞音量提醒。
- Master 端限制峰值并监控 NaN/Inf；发现异常立即将该 render slice 置零并记录本地诊断计数。
- 不承诺或实现“安全音量自动判断”，因为 App 无法完整知道耳机实际声压级。

## 5. AVAudioSession

默认配置：

```swift
category: .playback
mode: .default
options: [.mixWithOthers, .allowAirPlay, .allowBluetoothA2DP]
```

注意：实际可用 options 需以目标 SDK 编译验证；设置变更统一通过 `AudioSessionCoordinator`，Feature 不直接调用 `AVAudioSession`。

行为：

- App 能力开启 Background Modes / Audio。
- `mixWithOthers` 可在 Settings 关闭；关闭后重新激活 session。
- 电话、Siri、系统闹钟中断：暂停渲染，收到 `.shouldResume` 且用户未手动暂停时恢复。
- 耳机拔出：默认保留播放意图并跟随系统输出路线；用户可显式选择暂停而不切外放。
- 路线变化后重新读取 sample rate、channel count，并安全更新 DSP。
- Media services reset 后重建 graph、恢复场景和计时剩余状态。

## 6. 播放状态机

```text
idle
 └─ prepare → ready
ready
 └─ play → fadingIn → playing
playing
 ├─ pause → fadingOut → paused
 ├─ interruption → interrupted
 ├─ timerElapsed → fadingOut → ended
 └─ engineFailure → recovering → playing|failed
paused
 └─ play → fadingIn → playing
```

关键约束：

- UI 显示的 `playing` 只在 engine 真正开始渲染后更新。
- 用户主动暂停的意图优先于系统自动恢复。
- 状态变更带递增 revision，防止快速点击导致旧异步任务覆盖新状态。

## 7. Timer

- `TimerCoordinator` 保存 `startedAtContinuous`、`duration`、`fadeDuration`、`targetWallDate`。
- 运行时使用单调时钟计算剩余时长，避免系统时间修改导致跳变。
- `targetWallDate` 仅用于重启后的 UI 恢复与可读显示。
- Timer 到达 fade 起点后给 AudioEngine 下发基于绝对音频帧或单调时钟的 gain automation。
- App 被系统终止后不保证继续播放；重新打开时不错误恢复已过期 Timer。
- Timer 取消只移除自动化，不改变当前播放状态。

## 8. Now Playing 与远程控制

`NowPlayingCoordinator` 负责：

- `MPNowPlayingInfoCenter`：标题为场景名，副标题为主噪音类型，显示播放进度或 Timer 剩余。
- `MPRemoteCommandCenter`：play、pause；有至少两个保存场景时才启用 next/previous。
- AirPlay 交由系统 route picker。
- App 内状态变化 250ms 内同步到锁屏；远程命令回调转发给 AudioEngine actor。

## 9. 数据模型

## 9.1 SwiftData

```swift
@Model final class MixSceneEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var isFavorite: Bool
    var lastPlayedAt: Date?
    var schemaVersion: Int
    var layersData: Data
}
```

`layersData` 使用版本化 Codable payload：

```swift
struct MixScenePayload: Codable, Sendable {
    var version: Int
    var masterGainDB: Float
    var layers: [MixLayer]
}

struct MixLayer: Codable, Identifiable, Sendable {
    var id: UUID
    var sourceID: String
    var sourceKind: SourceKind
    var gainDB: Float
    var muted: Bool
    var tone: Float
    var warmth: Float
    var stereoWidth: Float
}
```

### 9.2 UserDefaults / AppStorage

仅保存：

- onboarding 完成状态。
- theme、haptics、volume reminder。
- route change 行为。
- mix with other audio。
- 最近场景 ID。

不得保存 StoreKit 真正权益结果；权益以 StoreKit transaction/currentEntitlements 为准。

### 9.3 迁移

- `schemaVersion` 与 payload `version` 分开。
- 未知音源 ID 保留为 placeholder layer，不丢弃整个场景。
- 迁移失败创建只读备份并显示恢复提示；不静默重置数据库。

## 10. StoreKit 2

产品：`com.example.drift.pro.lifetime`（正式 Bundle ID 确定后替换）。

`PurchaseService`：

- 启动时监听 `Transaction.updates`。
- 使用 `Transaction.currentEntitlements` 计算 Pro 状态。
- 购买前读取 `Product.products(for:)`，UI 不硬编码价格。
- 处理 success verified、success unverified、pending、userCancelled 和错误。
- 对 verified transaction 调用 `finish()`。
- Restore 使用 `AppStore.sync()` 后重新计算权益。
- 权益状态缓存仅用于启动占位；敏感操作以前台校验为准。

付费触发：

- 用户选择 Green/Grey/Blue。
- 添加第二或第三层。
- 保存第二个自定义场景。
- 使用 Shortcuts 或高级参数。

购买成功后保留 `PendingPremiumAction`，关闭付费墙时自动完成原动作。

## 11. 状态管理与并发

- 每个 Feature 使用 `@Observable @MainActor` Store 保存界面状态。
- AudioEngine、PurchaseService、SceneRepository 使用 actor 隔离。
- DSP render context 使用预分配 C/Swift buffer 与原子参数，不跨 actor hop。
- 长时间资产读取、频谱分析和数据库迁移在后台 priority task 执行。
- 所有可跨 actor 的模型遵守 `Sendable`。
- 页面消失只取消 UI 任务，不停止全局音频会话。

## 12. 错误处理

| 场景 | 行为 |
|---|---|
| Engine 启动失败 | 重新配置 session 一次；仍失败则显示可重试错误 |
| 单个环境资产损坏 | 静音该层，其他层继续，场景保留 |
| 路线不支持当前格式 | 重建 graph 并降级为硬件格式 |
| StoreKit 无网络 | 保留免费功能，显示内购暂不可用 |
| 数据库迁移失败 | 备份、进入只读恢复页，不清空 |
| 内存警告 | 释放未播放环境声 decoded cache，不停止当前层 |
| Media services reset | 重建 engine 并恢复用户最后意图 |

## 13. 性能预算

以 A15 或同级设备、屏幕关闭、48 kHz 为验收基线：

- 单颜色噪音：平均 CPU 目标低于 5%。
- 三层混音：平均 CPU 目标低于 10%。
- 常驻内存目标低于 120 MB；当前播放环境声缓存除外仍不得超过 180 MB。
- 主界面操作响应低于 100ms；首次可听声音低于 300ms（不含冷启动系统初始化）。
- 8 小时播放不出现持续内存增长，增长目标低于 10 MB。

性能门槛需要在真机 Instruments Energy Log、Time Profiler 和 Allocations 中验证，模拟器结果不能作为通过依据。

## 14. 测试策略

## 14.1 DSP 单元测试

- 固定 seed 生成 60 秒样本。
- FFT/Welch 方法估计 100 Hz–10 kHz 频谱斜率。
- 验证 White/Pink/Brown/Blue 斜率容差。
- 验证 DC offset、RMS、True Peak、NaN/Inf。
- 参数连续变化时检测相邻样本异常跃变。

## 14.2 Audio integration

- Engine 启停 100 次。
- 快速切换声音 50 次。
- 三层并发、mute、remove、replace。
- Timer 20 秒测试模式与 8 小时真实模式。
- 蓝牙连接/断开、AirPlay、耳机拔出。
- 电话/Siri/闹钟模拟和真机验证。
- Media services reset 恢复。

## 14.3 StoreKit

- 未购买、购买成功、取消、Pending、验证失败、恢复购买。
- 离线启动已购买用户。
- 退款/撤销后权益刷新。
- Family Sharing 配置启用时的共享权益。

## 14.4 UI 与无障碍

- Dynamic Type 到 Accessibility XXXL 不截断核心操作。
- VoiceOver 完成首次播放、Mixer、Timer、购买恢复。
- Reduce Motion 停止持续视觉动画。
- Light/Dark/System 三主题截图回归。
- iPhone SE 级宽度、标准 6.1 英寸、Max、iPad compact/regular size class。

## 14.5 长稳测试

- 两台不同系统/设备连续锁屏播放 8 小时。
- 每小时记录 engine running、route、sample rate、underrun、内存和 Timer drift。
- 结束后确认淡出时刻误差不超过 2 秒，且无突然静音或音量跳变。

## 15. 可观测性

本地滚动诊断日志仅保存最近 200 条结构化事件：

- engine start/stop/rebuild。
- route/interruption/media reset。
- timer started/fade/ended。
- asset decode failure。
- underrun count 与 render anomaly count。

日志不包含场景名称或用户输入。Settings 提供“Export diagnostics”生成文本文件，由用户主动分享。

## 16. 音频资产与许可流水线

六个颜色噪音实时合成；七个环境声使用本地 CC0 实地录音并保留程序化回退。全部统一登记在 `Product/Audio-Generation-Manifest.json`：

```json
{
  "policy": {
    "noiseColors": "app-owned procedural DSP code",
    "ambientPlayback": "bundled CC0 field recordings with procedural fallback",
    "bundledAudioLicense": "CC0 1.0 Universal",
    "outputSampleRate": 48000
  },
  "recordedAssets": [
    { "id": "rain", "sourceURL": "https://freesound.org/...", "processedSHA256": "...", "license": "CC0-1.0" }
  ]
}
```

构建脚本必须：

- 校验六个程序化颜色噪音和七个环境录音都有 manifest 项。
- 拒绝空许可证、未知来源、未登记录音和哈希不匹配。
- 确保 Release 源目录恰好包含七个已登记的 `m4a` 文件。
- App 内 Audio Licenses 页面区分程序化颜色噪音与 CC0 环境录音。

每个录音必须保留 SHA-256、来源、作者、许可、时长、处理方式和证明页；`CC-BY-NC`、空许可证和未知来源仍须被 Release 门禁拒绝。

## 17. App Review 准备

- 审核备注说明 Background Audio 用于用户主动播放的持续噪音。
- 提供实时生成、Mixer、Timer、Shortcuts 和离线场景，避免被视为单一音频封装。
- 所有第三方音频授权可按 asset ID 检索并导出。
- 付费功能在截图和描述中清楚标注。
- 医疗类关键词不进入产品描述、截图和元数据。

## 18. 实施阶段

### Phase 1：音频风险原型

- 实现 White/Pink/Brown SourceNode。
- 完成 8 小时后台播放和 interruption/route 测试。
- 建立频谱自动化测试。

### Phase 2：产品骨架

- Listen、Sounds、Studio、Timer、Saved。
- SwiftData 场景模型与恢复。
- Now Playing、Remote Commands、AirPlay。

### Phase 3：付费与内容

- Green/Grey/Blue。
- 三层混音与环境声循环。
- StoreKit 2、Paywall、恢复购买。
- 许可清单构建校验。

### Phase 4：发布质量

- 无障碍、性能、长稳、截图回归。
- 简体中文本地化。
- TestFlight 外部验证和 App Review 材料。

## 19. Definition of Done

功能只有同时满足以下条件才算完成：

1. 对应 PRD 验收标准通过。
2. 单元/集成测试覆盖正常、失败和恢复路径。
3. VoiceOver 和大字体可以完成核心任务。
4. 真机性能未超过预算。
5. 不新增未登记音频资产、网络请求或隐私数据。
6. UI 截图回归已审核，无截断、重叠和不可读对比度。
