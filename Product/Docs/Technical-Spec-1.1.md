# Drift 1.1 技术实现 Spec

版本：1.1
日期：2026-08-26
对应 PRD：`Product-Requirements-1.1.md`

## 1. 目标架构

```text
AppModel
├── AudioEngineController
│   ├── AVAudioSession / AVAudioEngine
│   ├── NowPlayingPresentation + artwork cache
│   ├── PlaybackIntent state machine
│   └── PlaybackHealthSnapshot
├── SleepTimerController
└── ShortcutRequestStore

DriftControlsExtension (iOS 18+)
└── ControlWidget -> shared OpenIntent -> host App -> validated preset request
```

Widget 扩展只声明系统控件和 App Intent，不持有 `AVAudioEngine`、SwiftData 容器或 RevenueCat。真正的播放与权益判断都在主 App。

## 2. Now Playing

新增纯值类型 `NowPlayingPresentation`：

```swift
struct NowPlayingPresentation: Equatable {
    var title: String
    var sourceSummary: String
    var timerSummary: String?
    var artworkSource: SoundSource
    var queueCount: Int
    var queueIndex: Int?
}
```

`AudioEngineController` 在主 actor 构造 `nowPlayingInfo`：

- `MPMediaItemPropertyTitle` = title
- `MPMediaItemPropertyArtist` = sourceSummary
- `MPMediaItemPropertyAlbumTitle` = timerSummary（存在时）
- `MPMediaItemPropertyArtwork` = 缓存的 `MPMediaItemArtwork`
- `MPNowPlayingInfoPropertyPlaybackRate` = 1/0
- `MPNowPlayingInfoPropertyIsLiveStream` = true
- queue count/index 仅在场景导航可用时发布

封面策略：环境声加载 Asset Catalog 照片；纯噪音使用 `UIGraphicsImageRenderer` 生成 600×600 色彩环封面。图片按 `SoundSource.sourceIdentifier` 缓存，Timer 每次 tick 不重绘。全部音层静音或不可用时清除旧的 Now Playing，避免锁屏残留上一场景。

远程命令 target 仅注册一次。Stop 使用 `stopCommand`；清除播放意图、停 engine、deactivate session、清除 Now Playing。

## 3. 系统控件

- 新 target：`DriftControlsExtension`，deployment target iOS 18.0。
- extension point：`com.apple.widgetkit-extension`。
- 控件 bundle 声明三个 `StaticControlConfiguration`，分别对应三个内置场景。
- intent 遵循 `OpenIntent`，并同时加入主 App 与 Widget Extension target；`perform()` 写入经过枚举校验的 preset 请求，由主 App 消费后播放。
- 主 App 只接受 `driftnoise` scheme、`play` host 与枚举中存在的 preset，冷/热启动都由 `onOpenURL` 进入现有权益和播放流程。
- URL 不包含用户文本、音量或任意文件路径；非法 URL 只记录技术事件并忽略。

## 4. 播放意图与恢复

状态：

```text
userStopped
userPaused
playing
interrupted(wasPlaying: Bool)
recovering(reason)
failed(reason)
```

实现可保持现有布尔 UI API，但内部必须区分：

- `wantsPlayback`: 用户最后一次明确意图。
- `resumeAfterInterruption`: 中断开始时的快照。
- `isRecoveringGraph`: 防止配置变化通知递归。

规则：

1. `play()` 设置 `wantsPlayback = true`。
2. public `pause()`/`stop()` 设置 `wantsPlayback = false` 并清除 resume flag。
3. interruption began 仅暂停 engine，不改变 wantsPlayback。
4. interruption ended 只有 wantsPlayback、snapshot、setting、shouldResume 全真才调用内部恢复。
5. media reset/configuration change/foreground check 只有 wantsPlayback 为真才恢复。

`PlaybackHealthSnapshot` 包含事件枚举、recoveryCount、failureCount、lastSuccessfulStart；只在 UserDefaults 保存非敏感数值和日期。Settings 诊断区显示摘要并继续支持导出完整技术日志。

## 5. 音色预设

```swift
enum SoundCharacterPreset { case deep, natural, clear }
```

- natural：恢复 `NoiseKind`/`AmbientKind` 的 defaultTone/defaultWarmth。
- deep：`tone = naturalTone - 0.18`，`warmth = naturalWarmth + 0.18`。
- clear：`tone = naturalTone + 0.18`，`warmth = naturalWarmth - 0.14`。
- 所有值 clamp 到 0...1；volume、width、mute、layer id 不变。
- AppModel 一次性更新全部层并通过既有 lock-free render command + smoothing 生效。
- Studio 入口沿用现有 RevenueCat `drift_pro` 权益；未解锁时不修改 layer，并转入现有 Paywall。

## 6. 测试矩阵

### 自动化

- metadata builder：无 timer、有 timer、1/3 层、队列 index。
- recovery decision：用户暂停、setting 关闭、无 shouldResume、允许恢复。
- sound character：方向、clamp、保持非音色字段。
- loop policy：crossfade 上限、equal-power 中点、wrapped frame。
- build：iOS 17 主 target + iOS 18 extension。

### 真机

- 锁屏封面/文字/Play/Pause/Stop/Previous/Next。
- 控制中心和 Action Button 三个场景冷/热启动。
- 电话、Siri、系统闹钟、AirPods 摘戴、蓝牙断开、AirPlay。
- 8 小时锁屏，检查非预期停止、爆音、Timer 和电量。

真机项以 `Product/QA-1.1-Device-Checklist.md` 记录设备、系统、开始/结束时间、结果与诊断附件。
