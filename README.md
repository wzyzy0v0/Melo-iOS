<div align="center">
  <img src="NeoMusic/Resources/Assets.xcassets/AppIcon.appiconset/icon-light.png" width="112" alt="Melo" />
  <h1>Melo iOS</h1>
  <p>iOS 27 原生仿 Apple Music 多源音乐播放器 —— 基于 NeoMusic v0.3.2 二改，融入 LX 补充音源、网易云云盘、歌曲评论区与跨端备份。</p>
  <p>
    <img src="https://img.shields.io/badge/iOS-27%2B-0078D4?style=flat-square" alt="iOS 27+" />
    <img src="https://img.shields.io/badge/SwiftUI-FrontAM-0078D4?style=flat-square" alt="SwiftUI FrontAM" />
    <img src="https://img.shields.io/badge/License-GPL--3.0-blue?style=flat-square" alt="GPL-3.0" />
  </p>
</div>

> 本项目基于 [NeoMusic](https://github.com/Fab1e2000/NeoMusic)（GPL-3.0）二改开源，仅用于学习交流和个人曲库管理，禁止闭源商用。软件本身不包含任何音频文件或音源脚本，详见文末「声明」。

## 功能

- **原生仿 Apple Music 体验**：完整继承 NeoMusic 原生交互、自定义底栏、沉浸模式、横屏双栏歌词、AutoMix 智能衔接与 iPad 适配。
- **双主源 + LX 补充音源**：保留本地无损与网易云双主源；支持导入 LX 自定义音源脚本，无版权或试听截断自动补位，也可切换为优先 LX 模式。
- **网易云云盘**：以「我的音乐云盘」原生融入资料库歌单列表，支持置顶、搜索、排队与播放。
- **歌曲评论区**：全屏播放器一键打开精彩热评与最新评论，支持引用回复与分页加载。
- **歌词与跨端互通**：支持多源歌词兜底与按歌曲微调时间轴偏移，并兼容 Windows 桌面端 [Melo](https://github.com/wzyzy0v0/Melo-Music) JSON 换机备份互导。
- **桌面小组件**：2×2 全幅封面桌面小组件，适配浅色、深色、透明与染色主屏。

## 下载安装

在 [Actions](https://github.com/wzyzy0v0/Melo-iOS/actions) 构建产物或 [Releases](https://github.com/wzyzy0v0/Melo-iOS/releases) 获取未签名 `.ipa`，使用 SideStore 自签安装。

发布正式版本后，也可在 SideStore 中添加软件源获取更新：

```
https://raw.githubusercontent.com/wzyzy0v0/Melo-iOS/main/source.json
```

- 需要 iOS 27 及以上。
- 签名时保留小组件扩展与共享权限，桌面小组件才能正常同步。
- 覆盖升级会保留本地音乐、歌单、音源脚本与登录状态。

## 从源码构建

需要 Xcode 27 与 XcodeGen：

```bash
brew install xcodegen
xcodegen generate
open NeoMusic.xcodeproj
```

## 作者

[wzyzy0v0](https://github.com/wzyzy0v0)

## 致谢

- [NeoMusic](https://github.com/Fab1e2000/NeoMusic) — 本项目二改底座与原生播放体验（GPL-3.0）
- [FrontAM](https://github.com/Fab1e2000/FrontAM) — 原生仿 Apple Music 界面组件
- [Melo](https://github.com/wzyzy0v0/Melo-Music) — 桌面端多源音乐播放器与备份格式互通
- [LX Music](https://github.com/lyswhut/lx-music-desktop) — 自定义音源脚本协议参考
- [LRCLIB](https://github.com/tranxuanthang/lrclib) — 开放歌词库
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — 工程生成
- [SideStore](https://github.com/SideStore/SideStore) — 自签安装与更新

## 声明

本项目是个人开发的非官方开源工具，与 Apple、网易云音乐及相关服务运营方无隶属、合作或授权关系。本项目不含任何受版权保护的音频内容或第三方音源脚本，在线功能需由使用者自行登录账号或导入合法脚本。

账号凭证与本地数据仅保存在设备本地（凭证存于系统钥匙串），不上传至开发者服务器。第三方许可说明保留在项目相应许可文件中。

如权利方认为本项目侵犯其合法权益，请通过 [GitHub Issues](https://github.com/wzyzy0v0/Melo-iOS/issues) 联系，开发者将及时处理。

## License

[GNU GPL-3.0](./LICENSE)
