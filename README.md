<div align="center">
  <img src="Melo/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="112" alt="Melo" />
  <h1>Melo iOS</h1>
  <p>iOS 27 原生仿 Apple Music 多源音乐播放器 —— 本地无损、网易云、LX 自定义音源、多源歌词、跨端互通与桌面小组件。</p>
  <p>
    <img src="https://img.shields.io/badge/iOS-27%2B-0078D4?style=flat-square" alt="iOS 27+" />
    <img src="https://img.shields.io/badge/SwiftUI-FrontAM-0078D4?style=flat-square" alt="SwiftUI FrontAM" />
    <img src="https://img.shields.io/badge/License-AGPL--3.0-blue?style=flat-square" alt="AGPL-3.0" />
  </p>
</div>

> 本项目以 GNU AGPL-3.0 协议开源，仅用于学习交流和个人曲库管理，禁止闭源商用。软件本身不包含任何音频文件或音源脚本，详见文末「声明」。

## 功能

- **原生界面**：仿 Apple Music 交互体验，支持自定义底部标签栏、沉浸模式、动态封面取色与 iPad 侧边栏。
- **多源曲库**：支持「文件」App 本地无损音乐、网易云音乐（登录同步歌单、每日推荐与搜索）及 LX 自定义音源脚本。
- **播放与歌词**：支持逐字与多源歌词、按歌曲微调时间轴偏移、Crossfade 交叉淡入淡出过渡与自动响度均衡。
- **跨端互通**：支持与 Windows 桌面端 [Melo](https://github.com/wzyzy0v0/Melo-Music) 互导 JSON 备份（歌单、喜爱列表、歌词偏移与过渡设置）。
- **系统集成**：提供 2×2 全幅封面桌面小组件、锁屏播放控制与灵动岛实时活动，适配浅色、深色与染色主屏。

## 下载安装

在 [Actions](https://github.com/wzyzy0v0/Melo-iOS/actions) 构建产物或 [Releases](https://github.com/wzyzy0v0/Melo-iOS/releases) 获取未签名 `.ipa`，使用 SideStore 自签安装。

发布正式版本后，也可在 SideStore 中添加软件源获取更新：

```
https://raw.githubusercontent.com/wzyzy0v0/Melo-iOS/main/source.json
```

- 需要 iOS 27 及以上。
- 签名时保留小组件扩展与共享权限，桌面小组件与灵动岛才能正常同步。
- 覆盖升级会保留本地音乐、歌单、音源脚本与登录状态。

## 从源码构建

需要 Xcode 27 与 XcodeGen：

```bash
brew install xcodegen
xcodegen generate
open Melo.xcodeproj
```

## 作者

[wzyzy0v0](https://github.com/wzyzy0v0)

## 致谢

- [FrontAM](https://github.com/Fab1e2000/FrontAM) — 原生仿 Apple Music 界面组件
- [NeoMusic](https://github.com/Fab1e2000/NeoMusic) — 界面布局、交互与小组件设计参考
- [Melo](https://github.com/wzyzy0v0/Melo-Music) — 桌面端多源音乐播放器与备份格式互通
- [LX Music](https://github.com/lyswhut/lx-music-desktop) — 自定义音源脚本协议参考
- [LRCLIB](https://github.com/tranxuanthang/lrclib) — 开放歌词库
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — 工程生成
- [SideStore](https://github.com/SideStore/SideStore) — 自签安装与更新

## 声明

本项目是个人开发的非官方开源工具，与 Apple、网易云音乐及相关服务运营方无隶属、合作或授权关系。本项目不含任何受版权保护的音频内容或第三方音源脚本，在线功能需由使用者自行登录账号或导入合法脚本。

账号凭证与本地数据仅保存在设备本地（凭证存于系统钥匙串），不上传至开发者服务器。第三方许可说明见 [NOTICE](./NOTICE)。

如权利方认为本项目侵犯其合法权益，请通过 [GitHub Issues](https://github.com/wzyzy0v0/Melo-iOS/issues) 联系，开发者将及时处理。

## License

[GNU AGPL-3.0](./LICENSE)
