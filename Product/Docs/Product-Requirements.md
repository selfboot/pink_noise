# Drift 产品需求文档（PRD）

版本：1.0  
日期：2026-08-24  
状态：研发与设计基线  
平台：iOS 17+，iPhone-first  

## 1. 产品摘要

Drift 是一款不注册、无广告、完全离线的颜色噪音与环境声播放器。它实时生成 White、Pink、Brown、Green、Grey、Blue 六类频谱噪音，并允许用户混入少量高品质环境声，保存为睡眠或专注场景。

产品不以“海量声音”竞争，而以四个明确结果竞争：

1. 三秒内开始播放想要的声音。
2. 锁屏后稳定连续播放一整夜。
3. 用户可以把声音从“明亮”连续调到“低沉”，而不必理解全部声学术语。
4. 免费功能不通过时长限制制造焦虑；Pro 使用一次性买断。

## 2. 市场与机会依据

基于 2026-08-24 的美国 App Store 调研：

- `pink noise`、`green noise`、`brown noise focus` 具有比 `white noise` 和 `sleep sounds` 更好的搜索机会。
- 精准的 Pink/Green Noise 竞品普遍采用每年约 25–80 美元订阅；部分精准竞品评分量仍较少。
- 头部白噪音产品的近期低分评论反复提到：原有无限播放被收回、订阅过贵、强制登录、广告、界面膨胀、夜间播放中断。
- 国内头部产品功能丰富，但广告、会员入口、监测与冥想功能使单纯想播放声音的用户操作成本较高。

因此产品切口为：

`选择声音目的 → 本地生成并混音 → 稳定后台播放 → 保存场景 → 一次性解锁高级控制`

## 3. 产品定位

### 3.1 一句话定位

一个诚实、安静、整夜可靠的离线噪音生成器。

### 3.2 目标用户

#### Persona A：对声音敏感的睡眠用户

- 年龄 22–45 岁。
- 住在临街、公寓或与他人合住的环境。
- 已尝试风扇、YouTube 长音频或订阅制睡眠 App。
- 需要稳定遮盖偶发说话声、交通声或室内机械声。

#### Persona B：需要稳定背景声的专注用户

- 学生、程序员、设计师或居家办公者。
- 容易被谈话声与环境变化打断。
- 希望快速切换 Pink、Brown 或自定义频谱，不需要冥想课程。

#### Persona C：旅行与陌生环境用户

- 经常住酒店、出差或乘坐长途交通工具。
- 网络不稳定或不愿消耗流量。
- 需要本地播放、定时渐弱和耳机拔出保护。

### 3.3 Jobs to be Done

- 当周围声音不可预测时，我希望立即播放稳定背景声，以便更容易进入睡眠或专注状态。
- 当预设不适合我时，我希望连续调整音色和混音比例，以便找到不刺耳也不轰头的声音。
- 当手机锁屏或网络断开时，我希望声音仍然可靠播放，以免在夜间被突然中断。

### 3.4 非目标

MVP 明确不做：

- 睡眠阶段监测、打鼾录音与医学分析。
- “治疗失眠、ADHD 或耳鸣”等医疗效果声明。
- 用户上传音频、公开社区与声音市场。
- 账号体系、跨平台云同步和社交分享。
- AI 生成音乐、冥想课程与聊天助手。
- 广告、付费墙倒计时或一小时免费播放限制。

## 4. 成功指标

### 4.1 北极星指标

每周完成至少三次、每次超过 20 分钟播放的活跃设备数。

### 4.2 首发验证指标

以下为产品决策门槛，不作为对外承诺：

- 首次启动至播放中位时间不高于 20 秒。
- 首次启动中至少 65% 的用户完成一次播放。
- 第 7 天留存达到 20% 以上，或留存用户中每周播放 3 次以上的比例达到 40%。
- 试用过 Pro 控制的用户中，买断转化达到 5% 以上。
- 8 小时后台播放测试中无非预期停止、无可听爆音、无计时失效。
- 与音频播放相关的崩溃率低于每 10,000 次会话 1 次。

## 5. 商业模式

### 5.1 免费版

- White、Pink、Brown 三种噪音。
- 每种噪音均可不限时播放。
- 30、60、90 分钟和整夜定时选项。
- 一个环境声：Soft Rain。
- 一个保存场景。
- 锁屏控制、后台播放与 AirPlay。
- 无广告、无需注册。

### 5.2 Pro 一次性买断

建议首发价格：美国 6.99 美元，中国大陆 38 元；通过 StoreKit 配置保留价格实验空间。

- Green、Grey、Blue 及后续颜色噪音。
- 频谱调节、暖度、深度与立体声宽度控制。
- 三层同时混音。
- 全部环境声与无限场景。
- 自定义渐弱时长。
- Siri/Shortcuts 快捷启动指定场景。
- 家庭共享（若对应 IAP 配置允许）。

### 5.3 订阅原则

MVP 不提供订阅。只有在持续发布原创实地录音、并能够稳定提供每月新增价值时，才评估可选内容订阅；已有买断权益不得被回收。

## 6. 信息架构

底部主导航保留三个入口：

1. **Listen**：当前播放、快速预设和最近场景。
2. **Sounds**：噪音颜色与环境声浏览。
3. **Saved**：用户保存的睡眠/专注场景。

全局入口：

- Listen 页右上角进入 Settings。
- 当前声音卡进入 Studio。
- Mini Player 在 Sounds 和 Saved 页保持可见。
- Timer 使用底部 Sheet，不占独立 Tab。

## 7. 核心用户流程

### 7.1 首次播放

`启动 → 选择 Sleep 或 Focus → 试听 Pink/Brown/White → 选择一个 → 开始播放 → 进入 Listen`

约束：引导最多三屏，所有问题可跳过；首次播放不要求购买、不要求通知权限、不要求账号。

### 7.2 自定义并保存

`Listen → 打开 Studio → 调整颜色/深度 → 添加环境声 → 调整各层音量 → 保存 → 命名或使用建议名称`

### 7.3 设置定时

`播放器 Timer → 选择时长或结束时间 → 选择渐弱长度 → Start Timer`

到时行为：声音平滑衰减到静音、播放器暂停、清除 Now Playing 计时；不播放闹钟声音。

### 7.4 恢复购买

`Settings → Drift Pro → Restore Purchases → StoreKit 校验 → 更新权益`

失败时提供可读错误与重试，不要求联系支持才能恢复。

## 8. 页面功能需求

## 8.1 Onboarding

目标：让用户在 20 秒内找到第一种合适声音。

内容：

- 欢迎页：说明 Offline、No ads、No account。
- 从 Sleep、Focus、Travel 中选择一个当前用途，默认选中 Sleep，可跳过。试听和完成引导后都使用所选用途。
- 声音偏好：Bright、Balanced、Deep 三个连续谱试听。
- 音量安全提示：默认低音量，可稍后在设置中关闭提醒。

验收标准：

- 任意步骤均可跳过。
- 试听切换不得出现爆音或明显停顿。
- VoiceOver 能说明每个选择的名称与当前状态。
- 完成后默认进入 Listen 且保持所选声音播放。

## 8.2 Listen / Home

核心内容：

- 当前场景名称、状态与计时剩余。
- 一个主视觉“频谱球”，反映当前声音的明亮/低沉和播放状态。
- 播放/暂停主按钮。
- Timer、Studio、AirPlay 三个次级操作。
- 最近场景与快速预设。
- Mini 状态：离线、本地生成，不显示无价值的睡眠分数。

验收标准：

- 冷启动恢复上次场景，但默认不自动播放；用户设置开启时除外。
- 播放按钮触达尺寸至少 56pt，其他操作至少 44pt。
- 播放状态在 100ms 内反馈，音频在 300ms 内可听。
- 锁屏后继续播放。

## 8.3 Sounds Library

分类：Noise Colors、Nature、Places。

MVP 内容：

- Noise Colors：White、Pink、Brown、Green、Grey、Blue。
- Nature：Soft Rain、Distant Thunder、Ocean Low Tide、Night Wind、Summer Night、Forest Stream、Warm Campfire、Morning Forest。
- Places：Box Fan、Night Train、Quiet Cabin。

每个项目显示：名称、简短听感说明、是否 Pro、试听按钮。颜色噪音说明应使用“频谱特征”而非医疗效果。

验收标准：

- 点击项目立即试听，再次点击停止。
- 当前试听项目有文字和图标双重状态，不只依赖颜色。
- Pro 内容可试听 30 秒，但不能加入或保存；试听结束平滑淡出。
- 搜索不是 MVP 要求，12 个以内内容使用分组浏览。

## 8.4 Studio / Mixer

功能：

- 最多三层音源。
- 每层可调整音量、静音、删除和替换。
- 颜色噪音层可调整 Tone（Bright ↔ Deep）、Warmth、Stereo Width。
- 场景主音量和实时播放控制。
- 保存为新场景或覆盖现有场景。

验收标准：

- 所有连续参数变化使用平滑过渡，不得出现咔嗒声。
- 删除当前唯一音源时播放器停止，并提供撤销。
- 免费用户触发 Pro 控制时才展示付费墙；不在启动时主动弹出。
- 保存名称为空时使用音源组合自动生成，例如“Deep Pink Rain”。

## 8.5 Timer Sheet

预设：20、45、60、90 分钟、End of day、Custom。

选项：

- 渐弱 1、5、10、20 分钟。
- “Keep screen dimly awake”不进入 MVP，避免能耗与误用。

验收标准：

- 结束时间明确显示为本地时间。
- 修改系统时间或发生夏令时变化时，已开始的持续时长计时不跳变。
- Timer 可取消，取消不会停止当前播放。

## 8.6 Saved Scenes

功能：

- 展示用户场景、系统推荐场景和最近使用。
- 左滑/上下文菜单支持重命名、复制、删除。
- 点击场景立即替换当前混音并播放。
- 免费用户最多保存一个自定义场景。

验收标准：

- 删除支持撤销。
- 场景数据本地持久化，升级 App 不丢失。
- 缺失音频资源时保留场景并提示修复，不静默删除。

## 8.7 Paywall

展示原则：只在用户主动使用 Pro 功能时出现。

内容：

- 标题：Keep it simple. Keep it yours.
- 四项权益：All noise colors、3-layer mixing、Unlimited scenes、Shortcuts。
- 一次性价格和“Pay once”标签。
- Restore Purchases、Privacy、Terms。
- 不使用假倒计时、默认勾选订阅或难以关闭的设计。

验收标准：

- 关闭按钮首次渲染即存在，触达至少 44pt。
- 购买、取消、Pending、失败和已拥有状态均有明确反馈。
- 购买成功后返回原动作并自动完成，不要求用户再次操作。

## 8.8 Settings

分组：Playback、Appearance、Safety、Drift Pro、About。

设置项：

- Mix with other audio。
- Headphones disconnected：Pause / Continue on speaker（默认 Pause）。
- Resume after interruption（默认仅系统建议恢复时）。
- Theme：System / Light / Dark。
- Haptics。
- Volume reminder。
- Drift Pro 状态与恢复购买。
- Audio licenses、Privacy、Terms、Support、Version。

验收标准：

- 设置即时生效并本地保存。
- Audio licenses 可查看每项素材来源、作者和许可。
- App 在无网络时除购买/恢复外不展示错误横幅。

## 8.9 Lock Screen / Control Center

Now Playing 信息：场景名、主声音类型、App 图标、Timer 剩余时间。

操作：播放/暂停、上一/下一个保存场景（若系统媒体控件允许）、AirPlay。

验收标准：

- 锁屏状态与 App 内状态一致。
- 耳机拔出默认由系统切到可用输出并继续；开启隐私暂停设置时立即暂停。
- 电话、Siri、闹钟打断后按系统 `shouldResume` 信号决定恢复。

## 9. 声音内容规范

### 9.1 颜色噪音

- White、Pink、Brown、Blue 必须由本地 DSP 实时生成。
- Green 和 Grey 没有唯一行业曲线；App 内必须公开简化频谱说明，不暗示医学标准。
- 所有颜色噪音使用同一感知响度基线，切换时不得因电平差异产生“更有效”的错觉。

### 9.2 环境声

- Rain、Thunder、Ocean、Wind、Summer Night、Forest Stream、Campfire、Forest Morning、Fan、Train、Cabin 使用明确允许商业嵌入的 CC0 1.0 实地录音，并保留本地 DSP 故障回退。
- 每个录音必须进入构建期资产台账，记录来源页、作者、许可、原始预览哈希、处理后哈希、时长和处理方式。
- 构建门禁必须确保仅存在十一个已登记录音，文件缺失、数量变化或哈希变化都应令 Release 构建失败。
- 禁止 CC BY-NC、来源不明、“YouTube 免费音频”或仅允许个人使用的素材。

## 10. ASO 与上架定位

建议英文元数据：

- App 名称：`Drift: Pink Noise & Focus`
- 副标题：`Brown, Green & Fan Sounds`
- 关键词候选：`box,deep,thunderstorm,nature,ambient,calm,study,offline,machine`

第一张商店截图传达：`No ads. No account. Plays all night.`

不得使用：`cure insomnia`、`ADHD treatment`、`tinnitus therapy` 等未经证实的医疗声明。

## 11. 隐私与数据

- MVP 不创建账号、不采集麦克风、不读取健康数据、不上传播放历史。
- 场景、设置与权益缓存全部保存在设备上。
- 若接入分析，只采集匿名的功能事件，不包含自定义场景名称、时间表或设备广告标识。
- 用户可在 Settings 查看隐私说明和关闭可选分析。

## 12. 无障碍

- 支持 VoiceOver、Dynamic Type、Increase Contrast、Reduce Motion。
- 颜色噪音选择必须同时显示名称和频谱描述，不能仅凭色块识别。
- 所有按钮至少 44×44pt；主播放按钮建议 64pt。
- 波形和频谱球是装饰时从无障碍树隐藏；状态通过文字播报。
- Reduce Motion 开启时，频谱球停止持续动画，只保留播放状态变化。

## 13. 分析事件

事件命名使用动词过去式，不发送自由文本：

- `onboarding_completed`：选择目的与初始谱系，不含用户输入。
- `playback_started`：sourceType、sceneKind、entryPoint。
- `playback_completed`：durationBucket、endedBy。
- `timer_started`：durationBucket、fadeBucket。
- `scene_saved`：layerCount、containsEnvironment。
- `paywall_viewed`：triggerFeature。
- `purchase_completed`：productId、storefront。
- `audio_interrupted`：reason、resumeOutcome。

## 14. MVP 发布门槛

以下全部满足才能进入外部 TestFlight：

1. 六类颜色噪音的频谱与响度测试通过。
2. 三层混音、参数平滑、渐弱计时通过自动化和人工试听。
3. 飞行模式下除购买外所有核心功能可用。
4. 连续 8 小时锁屏播放在两代真机上无非预期停止。
5. 电话/Siri/闹钟、蓝牙断开、耳机拔出、音频路线切换行为通过。
6. 所有环境声均具备完整许可台账。
7. StoreKit 购买、取消、Pending、恢复购买与家庭共享状态完成沙盒测试。
8. VoiceOver 可完成首次播放、设置 Timer、保存场景和恢复购买。
9. App Review 说明包含后台音频用途、实时生成能力与素材授权路径。

## 15. 后续版本候选

- v1.1：Apple Watch 快速启动、StandBy/Widget、更多自录场景。
- v1.2：可选 iCloud 场景同步，不引入账号。
- v1.3：频谱可视化校准、Shortcuts 参数化创建场景。
- 暂不承诺：睡眠监测、内容订阅、公开社区。
