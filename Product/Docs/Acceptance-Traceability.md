# Drift 需求与验收追踪

版本：1.0  
日期：2026-08-24  

此文件把产品目标映射到实施证据，防止“页面看起来完成”但核心可靠性、授权或购买恢复未完成。

| ID | 需求 | 设计证据 | 技术证据 | 发布证据 |
|---|---|---|---|---|
| PR-01 | 三秒内开始播放 | Listen 主播放按钮、Onboarding 试听 | AudioEngine 预热、300ms 首次可听预算 | 首次任务可用性测试 |
| PR-02 | 完全离线核心体验 | Settings/Listen 的 Offline 文案 | MVP 无后端；颜色噪音本地 DSP | 飞行模式回归 |
| PR-03 | 整夜可靠播放 | Timer、Now Playing、耳机保护设计 | Background Audio、状态机、8 小时长稳 | 两代真机 8 小时报告 |
| PR-04 | 不限时免费核心声音 | Paywall 仅由 Pro 操作触发 | 免费 entitlement 允许 White/Pink/Brown 无限播放 | StoreKit 沙盒场景 |
| PR-05 | 六类噪音与环境声扩展 | Sounds 颜色/自然/场所三类目录 | 6 个 48 kHz 程序化噪音生成器、7 段 CC0 环境录音、有限值/非静音/削波/频谱相对关系测试 | 频谱报告与人工试听 |
| PR-06 | 三层混音 | Studio 三层 Layer Card | 稳定 Audio Graph、参数 smoothing | 混音集成测试 |
| PR-07 | Timer 渐弱 | Timer Sheet | 单调时钟 + dB 域 automation | 前后台计时漂移测试 |
| PR-08 | 场景保存 | Saved、Studio Save | SwiftData + payload 迁移 | 升级/恢复/缺失资产测试 |
| PR-09 | 一次性 Pro | Paywall 的 One time / No subscription | StoreKit 2 非消耗型 IAP | 成功、取消、Pending、恢复、撤销 |
| PR-10 | 无账号无广告 | Onboarding 与 Paywall 文案 | 无 auth/ads SDK | 依赖与网络审计 |
| PR-11 | 音频素材合法 | Settings / Audio licenses | 6 项生成器与 7 段录音 manifest + 构建期 SHA-256 校验 | Release 资产台账 |
| PR-12 | 锁屏控制 | Listen/Mini Player 状态 | MPNowPlayingInfoCenter/RemoteCommandCenter | 真机锁屏与 AirPlay 测试 |
| PR-13 | 耳机拔出策略 | Settings 可选“暂停，不切外放” | 系统 route handoff、graph 自恢复与显式 Play 重试 | 有线/蓝牙真机测试 |
| PR-14 | 无障碍 | 44pt 控件、文字辅助颜色 | Dynamic Type/VoiceOver/Reduce Motion | 无障碍任务测试 |
| PR-15 | 非医疗定位 | Sounds 听感文案 | 无健康数据和医疗算法 | 元数据/截图/文案审核 |
| PR-16 | Now Playing 2.0 | 锁屏封面、混音与 Timer 信息 | metadata builder、artwork cache、Stop/Previous/Next | 真机锁屏与控制中心清单 |
| PR-17 | 系统快捷控制 | iOS 18+ 控制中心/锁屏/Action Button | WidgetKit Control + shared OpenIntent | 冷/热启动真机清单 |
| PR-18 | 用户播放意图优先 | Settings 恢复选项与诊断摘要 | wantsPlayback 恢复决策、前台健康检查 | 电话/Siri/蓝牙/8 小时真机清单 |
| PR-19 | 快速音色与真实场所声 | Studio 低沉/自然/清晰 | 长实录、专属 loop、character preset 与 fingerprint 测试 | 耳机/扬声器盲听 |

## 页面覆盖

| 页面 | PRD | 设计稿 | 关键状态 |
|---|:---:|:---:|---|
| Onboarding | 已定义 | 已定义 | 未选择、已选择、跳过 |
| Listen | 已定义 | 已定义 | Playing、Paused、Timer active |
| Sounds | 已定义 | 已定义 | Free、Pro、Previewing |
| Studio | 已定义 | 已定义 | 1–3 layers、Dirty、Saving |
| Timer Sheet | 已定义 | 已定义 | Preset、Custom、Active |
| Saved | 已定义 | 已定义 | Empty、Free limit、Populated |
| Paywall | 已定义 | 已定义 | Loading、Purchasing、Pending、Owned、Error |
| Settings | 已定义 | 已定义 | Free/Pro、Offline、Restore result |

## 当前交付验收

- [x] 产品目标、用户、范围、流程、变现与非目标。
- [x] 每个核心页面的功能和验收标准。
- [x] iOS 音频引擎、DSP、后台播放、计时和 StoreKit 方案。
- [x] 数据、隐私、素材许可和无障碍方案。
- [x] Dark/Light 设计 token、组件和 8 个页面布局。
- [x] 交互式高保真页面稿已渲染，并完成 8 页面逐页视觉检查。
- [x] 已完成 736px/360px、Dark/Light 与核心交互的设计验收。
- [x] 已实现 iOS 17+ SwiftUI 工程、六类颜色噪音实时生成，以及八种自然声与三种场所声的本地 CC0 录音播放与程序化回退。
- [x] 已实现三层混音、Mute、Tone/Warmth/Width、主音量、睡眠定时渐弱与重启恢复、SwiftData 场景保存/覆盖/迁移。
- [x] 已实现后台音频、锁屏播放/暂停/上一场景/下一场景、AirPlay 路由器、系统中断/媒体服务重置与耳机断开策略。
- [x] 已实现 RevenueCat 一次买断的 Offering、购买、Pending、权益缓存/排序/刷新、退款降级与恢复代码路径；未配置时安全降级。
- [x] 已实现 Pro Shortcuts，可启动内置或用户收藏场景；购买成功后自动续接原请求。
- [x] 已完成 63 项单元/集成/DSP 测试与 16 项 UI 测试；本次新增恢复策略、Now Playing、音色、Control URL 与空闲中断状态覆盖均通过，完整结果见 `Product/Implementation-QA/1.1-verification.md`。
- [x] 已完成 iOS 17 主 App + iOS 18 Control Widget Extension 的 Release 模拟器构建、嵌入二进制校验与 App Intents metadata 提取。
- [x] Release 显示关闭持续播放采样为 6.3% CPU、33 MB physical footprint，低于 8% / 80 MB 实施预算。
- [x] 已完成 6 个程序化噪音与 7 段 CC0 环境录音的构建期授权清单门禁，并校验录音文件 SHA-256。
- [x] 已完成 Light/Dark、简体中文、iPhone SE、iPad Pro 与 Listen/Saved XXXL Dynamic Type 界面截图验收。
- [ ] 依赖所有者配置：App Store Connect 商品、Drift 专属 RevenueCat Key/Offering、正式隐私与支持地址。
- [ ] 依赖真机：购买沙盒、锁屏/AirPlay/蓝牙、VoiceOver/Dynamic Type 与 8 小时后台长稳测试。
