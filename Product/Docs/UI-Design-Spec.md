# Drift UI/UX 设计规范

版本：1.0  
日期：2026-08-24  
目标设备：iPhone 15 Pro 逻辑画布 393×852pt；同时适配 320pt 以上宽度  

## 1. 设计方向

Drift 的视觉关键词是：**安静、可信、触感、克制**。

界面避免睡眠 App 常见的星空插画、课程瀑布流和夸张“睡眠分数”。核心视觉是一个由细小颗粒和软波纹构成的 Frequency Orb，用来表达声音正在本地生成。播放时有缓慢呼吸感，暂停时收拢为静态圆环。

设计采用 dark-first，但完整支持系统浅色模式。深色模式用于夜间舒适度，浅色模式保持柔和低对比背景，不使用纯白大面积闪光。

## 2. 品牌

### 2.1 工作名称

- 产品品牌：`Drift`
- App Store 名称：`Drift: Pink Noise & Focus`
- 中文展示名：`Drift 声音色谱`
- 标语：`Find your quiet.` / `找到属于你的安静。`

正式发布前必须完成商标、域名和 App Store 重名检索；设计稿中的 Drift 是工作名称。

### 2.2 App Icon 概念

- 圆角方形底色使用 Midnight。
- 中心为三条不闭合、轻微错位的同心频谱环。
- 环从 Pink 过渡到 Sage，再到 Amber，表达 Pink/Green/Brown。
- 不使用月亮、云朵、耳机和字母 D，避免同类化。

## 3. Design Tokens

## 3.1 色彩

### Dark

| Token | Hex | 用途 |
|---|---|---|
| Midnight 950 | `#070912` | App 背景 |
| Midnight 900 | `#0E1220` | 底部导航、Sheet |
| Midnight 800 | `#171C2B` | 卡片/控件表面 |
| Midnight 700 | `#252B3D` | 分割与控件轨道 |
| Cloud 50 | `#F6F5F2` | 主文字 |
| Cloud 300 | `#B8BCC8` | 次级文字 |
| Pink 400 | `#F5A5B8` | Pink Noise/主强调 |
| Sage 400 | `#84D1B0` | Green Noise/成功状态 |
| Amber 400 | `#D7A56D` | Brown Noise |
| Ice 300 | `#B7CBEF` | White/Grey Noise |
| Violet 400 | `#A89BEA` | Blue/高级控制 |

### Light

| Token | Hex | 用途 |
|---|---|---|
| Mist 50 | `#F3F1ED` | App 背景 |
| Mist 100 | `#EAE7E2` | 底部导航、Sheet |
| Cloud 0 | `#FFFFFF` | 浮层和卡片 |
| Ink 900 | `#171923` | 主文字 |
| Ink 600 | `#626777` | 次级文字 |
| Pink 600 | `#B74F6B` | Pink Noise/主强调 |
| Sage 700 | `#28765C` | Green Noise |
| Amber 700 | `#89572E` | Brown Noise |
| Blue 700 | `#3E5E9A` | Grey/Blue Noise |

大面积渐变仅用于 Frequency Orb 和付费页背景光晕；普通卡片不使用彩色渐变。

## 3.2 字体

使用系统 SF Pro，支持 Dynamic Type。

| Style | 建议基线 | Weight | 用途 |
|---|---:|---:|---|
| Display | 34pt | Semibold | 当前场景名/付费标题 |
| Title 1 | 28pt | Semibold | 页面标题 |
| Title 2 | 22pt | Semibold | 分区标题 |
| Headline | 17pt | Semibold | 卡片标题/按钮 |
| Body | 17pt | Regular | 正文与主要控件 |
| Callout | 16pt | Regular | 参数值/说明 |
| Footnote | 13pt | Regular | 许可、状态、辅助文字 |

设计稿可显示固定基线，但工程必须使用语义 `Font`，不可硬编码导致大字体失效。

## 3.3 间距与形状

- 基础网格：4pt；主要布局按 8pt 倍数。
- 页面左右边距：20pt。
- Section 间距：28–32pt。
- 主要卡片圆角：24pt。
- 普通控件圆角：16pt。
- 圆形播放按钮：64pt。
- 最小触达：44×44pt。
- 底部 Tab 高度：约 78pt，包含 Safe Area。
- Sheet 顶角：28pt。

阴影只用于浮层、Mini Player 和付费购买按钮；列表卡片主要靠明度与空间分层。

## 4. 动效与触感

### 4.1 Frequency Orb

- 播放：24–32 秒一个缓慢呼吸周期，颗粒相位持续低速漂移。
- 切换噪音：600ms 颜色和形状 morph，不瞬间闪烁。
- 参数拖动：Orb 形态跟随，但使用 80–120ms 平滑。
- 暂停：250ms 缩小 4%，粒子停止，保留静态环。
- Reduce Motion：不持续动画，只在状态切换时做 150ms opacity/crossfade。

### 4.2 Haptics

- 播放/暂停：light impact。
- Timer 启动和场景保存：success notification。
- 参数拖动不连续震动，仅跨越 Neutral 中点时轻触一次。
- 用户关闭 Haptics 后全局禁用。

## 5. 核心组件

## 5.1 Noise Chip

内容：频谱颜色点、名称、简短听感词，例如 `Pink · Balanced`。选中状态使用填充和 checkmark，不仅改变颜色。

## 5.2 Sound Row

左侧 44pt 声音图标，中间名称/说明，右侧试听按钮；Pro 项目在名称旁显示小型 `PRO` 标签，但不使用锁覆盖整个项目。

## 5.3 Layer Card

显示音源图标、名称、Mute、更多操作和一条音量 slider。高级参数展开后保持同一卡片，不打开多层弹窗。

## 5.4 Frequency Slider

横向轨道左端 Deep、右端 Bright，中点有可感知刻度；轨道本身从 Amber/Sage 过渡到 Ice，但标签始终存在。

## 5.5 Mini Player

在 Sounds/Saved 底部导航上方显示：小 Orb、场景名、Timer、播放按钮。点击除播放按钮外区域回到 Listen。

## 5.6 Primary Button

Dark 模式使用 Cloud 50 背景与 Midnight 950 文字；Light 模式相反。购买按钮可增加极淡的 Pink/Sage edge glow，但正文操作不使用多彩渐变按钮。

## 6. 页面设计

## 6.1 Onboarding — Find your quiet

布局：

1. 顶部 52pt Safe Area，下方右上角 Skip。
2. 中央约 220pt Frequency Orb。
3. 标题 `What do you need right now?`
4. Sleep、Focus、Travel 三个大选项卡。
5. 底部 Continue 主按钮。

视觉状态：首次显示 Pink/Sage/Amber 的低饱和光晕；选择 Sleep 后 Orb 变深、更慢。

## 6.2 Listen — Pink Rain

布局：

1. 顶栏：问候 `Good evening`、设置按钮。
2. 场景名 `Pink Rain` 和 `Pink noise + Soft rain`。
3. 260pt Frequency Orb 主视觉。
4. 主播放按钮位于 Orb 下方。
5. Timer、Studio、AirPlay 三个等权操作。
6. `For tonight` 横向预设：Deep Rest、Soft Focus、Quiet Cabin。
7. 底部三 Tab。

核心信息只有声音和控制，不放连续天数、睡眠评分或推广 Banner。

## 6.3 Sounds — Explore sound colors

布局：

1. Large Title `Sounds`。
2. 顶部 `Noise colors / Nature / Places` 分段控件。
3. Noise Colors 使用 2 列卡片：White、Pink、Brown、Green、Grey、Blue。
4. 每张卡显示微型频谱线、听感词和试听状态。
5. Mini Player + Tab Bar。

内容少于 12 项时不放搜索框，减少无意义 chrome。

## 6.4 Studio — Shape the sound

布局：

1. 顶栏 Cancel、`Studio`、Save。
2. 紧凑 Orb 和总音量。
3. 三张 Layer Card：Pink Noise、Soft Rain、空的 Add Layer。
4. 选中 Pink 层后显示 Tone、Warmth、Width 三个参数。
5. 底部保持播放控制，不显示主 Tab。

拖动参数时参数值显示在 slider 标题行，避免弹出 tooltip 遮住手指。

## 6.5 Timer Sheet — Fade into quiet

布局：

1. 拖拽指示器、标题和结束时间 `Ends at 11:42 PM`。
2. 2×3 时长网格。
3. `Fade out` 单选分段。
4. 底部 `Start timer`。

选中时长使用边框内填充与 checkmark，不依赖颜色；背景覆盖 Listen 但保留可识别的暗化 Orb。

## 6.6 Saved — Your quiet places

布局：

1. Large Title `Saved`，右上角 Edit。
2. `Recently played` 大场景卡，显示三层混音和一键播放。
3. `Your scenes` 纵向列表。
4. 免费用户底部轻量说明 `1 of 1 custom scenes`，不主动弹 Paywall。
5. Mini Player + Tab Bar。

## 6.7 Paywall — Drift Pro

布局：

1. 首屏即显示关闭按钮。
2. 160pt 三色频谱环。
3. 标题 `Keep it simple. Keep it yours.`
4. 四条权益，每条用 20pt 线性图标。
5. 价格卡：`$6.99 · One time`，附 `No subscription`。
6. 购买主按钮、Restore、Terms、Privacy。

避免倒计时、优惠假标签、价格字体远大于价值说明。

## 6.8 Settings

布局：

1. Large Title `Settings`。
2. Playback：Mix with other audio、Headphones disconnected、Resume after interruption。
3. Experience：Appearance、Haptics、Volume reminder。
4. Drift Pro：当前状态/升级或已购买。
5. About：Audio licenses、Privacy、Support、Version。

使用 iOS 原生 grouped list 语义，但表面和间距与 Drift token 对齐。

## 7. 适配规则

### 7.1 窄屏

- 320–374pt：Orb 最大 220pt；预设改为纵向或可横向滚动的单行卡。
- Studio 参数标签允许换行，但 slider 保持完整宽度。
- Paywall 权益压缩垂直间距，关闭按钮和购买按钮始终可见。

### 7.2 大屏/iPad

- Listen 内容最大宽度 560pt，居中显示，不把 Orb 无限放大。
- Sounds 使用最多 3 列。
- Studio 在 regular width 下采用左侧 Layers、右侧 Parameters 双栏。
- Settings 使用 NavigationSplitView 时仍保持单层设置结构。

## 8. 状态设计

所有核心页面必须提供：

- Loading：仅 StoreKit 或首次资产解码；颜色噪音不应长期 loading。
- Empty：Saved 无自定义场景时提供一个推荐场景和创建按钮。
- Error：音频启动失败、购买失败、单个资产损坏。
- Offline：核心页面不显示错误；Paywall 显示内购暂不可用。
- Playing/Paused/Fading/Interrupted。
- Free/Pro/Pending purchase/Revoked。

## 9. 文案语气

- 简短、具体、低刺激。
- 不使用“修复你”“完美睡眠”“科学治愈”。
- 用 `Deep and steady`，不用 `Eliminate anxiety`。
- 用 `Masks changing background sound`，不用 `Treats tinnitus`。
- 错误文案说明下一步，例如：`Audio paused when headphones disconnected.`

## 10. 视觉验收清单

1. 8 个页面均有 393×852pt 高保真设计状态。
2. 主任务在每页 3 秒内可识别。
3. 主按钮与关闭按钮均满足 44pt 触达。
4. Dark/Light 下文字与控件具有清晰对比度。
5. Dynamic Type 放大时不遮挡播放、Timer、购买和恢复购买。
6. 颜色含义都有名称、图标或状态文字配合。
7. Reduce Motion 下没有持续粒子漂移。
8. 截图检查无横向溢出、裁切、重叠和底部 Safe Area 遮挡。
