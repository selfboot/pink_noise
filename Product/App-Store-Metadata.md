# Drift App Store metadata

The files in [fastlane/metadata](../fastlane/metadata) are the source of truth for the store listing.

## iOS 1.4 · 2026-12-29

The app and the App Store draft cover eight languages. Each locale has a name, subtitle, search keywords, promotional text, description, release notes, support URL, marketing URL, privacy policy URL and copyright. The English and Simplified Chinese entries retain their store names and include the new release notes.

| Language | Locale | Name | Subtitle |
| --- | --- | --- | --- |
| [English (US)](../fastlane/metadata/en-US) | en-US | Pink Noise: Sleep & Focus | Brown, White & Fan Sounds |
| [简体中文](../fastlane/metadata/zh-Hans) | zh-Hans | 粉红噪音：白噪音与助眠 | 棕噪音、雨声与专注 |
| [繁體中文](../fastlane/metadata/zh-Hant) | zh-Hant | 粉紅噪音－白噪音與助眠音效 | 雨聲、棕色噪音與睡眠計時器 |
| [日本語](../fastlane/metadata/ja) | ja | ピンクノイズ - 睡眠と集中のための環境音 | ホワイトノイズ、雨音、波の音とおやすみタイマー |
| [한국어](../fastlane/metadata/ko) | ko | 핑크 노이즈 - 수면과 집중을 위한 백색소음 | 빗소리와 파도 소리, 취침 타이머 |
| [Deutsch](../fastlane/metadata/de-DE) | de-DE | Pink Noise – Rosa Rauschen | Weißes Rauschen zum Schlafen |
| [Français](../fastlane/metadata/fr-FR) | fr-FR | Pink Noise – Bruit rose | Bruit blanc, sommeil et pluie |
| [Español (España)](../fastlane/metadata/es-ES) | es-ES | Pink Noise - Dormir y estudiar | Ruido blanco, rosa y marrón |

Open the [offline preview](App-Store-Screenshots/Preview-1.4-A2/index.html) to switch languages and inspect the six iPhone and four iPad images with their copy.

## Historical ASO notes for 1.2.0 (44) · 2026-10-06

### English

- Name: `Pink Noise: Sleep & Focus`
- Subtitle: `Brown, White & Fan Sounds`
- Promotional text: `Find your calm with six noise colors, immersive nature recordings, custom mixes, gentle timers, and offline background playback.`
- Keywords: `green,rain,ocean,ambient,calm,study,offline,relax,thunder,airplane,train,machine,timer,deep,reading`

The name and subtitle intentionally cover the core relevant queries without
repeating them in the keyword field: pink noise, brown noise, fan sounds, sleep
sounds and focus. The keyword field then expands coverage to green noise,
rain, ocean, ambient, study, offline, thunder, airplane, train and timer searches.

### 简体中文

- 名称：`粉红噪音：白噪音与助眠`
- 副标题：`棕噪音、雨声与专注`
- 推广文本：`六种颜色噪音、沉浸自然实录、双声混音和柔和定时；离线播放，不需要账号，也没有广告。`
- 关键词：`睡眠,放松,海浪,风扇,自然声,环境音,学习,离线,冥想,噪音机,睡觉,平静,雷雨,飞机,火车,入睡,工作,海洋,咖啡馆,机舱`

名称和副标题优先覆盖“白噪音、粉红噪音、棕噪音、雨声、助眠、专注”，关键词字段补充睡眠、海浪、风扇、自然声、环境音、学习、离线、冥想、雷雨、飞机和火车等长尾搜索。

### Store configuration

- Primary category: Lifestyle
- Secondary category: Music
- App price: Free, USA base territory
- Availability: 175 territories; automatically include new territories
- Release: Manual after approval
- Pro product: `com.daemonzhao.driftnoise.pro.lifetime`, non-consumable one-time purchase
- Localizations: English (U.S.) and Simplified Chinese
- Screenshots per locale for 1.2.0: six iPhone screenshots (1320 × 2868, `APP_IPHONE_67`) and four 13-inch iPad screenshots (2064 × 2752, `APP_IPAD_PRO_3GEN_129`)

## Claims to avoid

Do not use medical or therapeutic claims such as “cures insomnia,” “ADHD treatment,” or “tinnitus therapy.”
