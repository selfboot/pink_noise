# Drift UI 视觉验收记录

日期：2026-08-24  
浏览器：Chromium 1.57 / headless  
结果：通过

## 覆盖矩阵

| 检查项 | 尺寸 / 主题 | 结果 |
|---|---|---|
| Onboarding、Listen、Sounds、Studio | 736 × 1050 / Dark | 通过 |
| Timer、Saved、Drift Pro、Settings | 736 × 1050 / Dark | 通过 |
| Listen | 736 × 1050 / Light | 通过 |
| Sounds、Studio | 360 × 1200 / Dark | 通过 |
| Settings | 360 × 1200 / Light | 通过 |

## 检查内容

- 8 个页面可通过顶部导航独立切换，激活态与内容一致。
- 手机框架、Safe Area、Dynamic Island、底部导航和浮层层级正确。
- 360px 宽度无横向溢出；长页面内容完整，无控件遮挡。
- 浅色和深色主题均保持足够的文字、边框和状态对比度。
- 播放暂停、噪音选择、混音滑杆、Timer 预设和 Pro 解锁提供可操作反馈。
- 页面使用颜色之外的文字、图标、描边或勾选表达状态。

## 截图证据

- `output/playwright/contact-sheet-dark.png`：8 个 Dark 页面总览。
- `output/playwright/contact-sheet-responsive.png`：Light 与 360px Narrow 总览。
- `output/playwright/*-dark.png`、`*-light.png`、`*-narrow-*.png`：逐页原始截图。
