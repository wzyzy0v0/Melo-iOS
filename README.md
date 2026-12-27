<div align="center">
  <img src="./NeoMusic/Resources/Assets.xcassets/AppIcon.appiconset/icon-light.png" width="96" height="96" alt="Melo" />
  <h1>Melo</h1>
  <p>iOS 27 原生多源音乐播放器 —— 本地无损 + 网易云与云盘 + LX 自定义音源与多源搜索 + 流光背景逐字歌词 + AutoMix 智能衔接。</p>
  <p>
    <a href="https://github.com/wzyzy0v0/Melo-iOS/actions"><img src="https://img.shields.io/badge/Build-iOS%2027%2B-0078D4?style=flat-square" alt="iOS 27+" /></a>
    <img src="https://img.shields.io/badge/SwiftUI-iOS%2027%2B-0078D4?style=flat-square" alt="SwiftUI iOS 27+" />
    <img src="https://img.shields.io/badge/License-AGPL--3.0-blue?style=flat-square" alt="AGPL-3.0" />
  </p>
</div>

> 本项目以 GNU AGPL-3.0 协议开源，仅用于学习交流和个人曲库管理，禁止闭源商用。软件本身不带任何音频文件或音源脚本，在线功能需要自行登录对应账号或导入脚本，详见 [DISCLAIMER.md](./DISCLAIMER.md)。

## 下载安装

在 [Actions](https://github.com/wzyzy0v0/Melo-iOS/actions) 最新构建产物或 [Releases](https://github.com/wzyzy0v0/Melo-iOS/releases) 获取未签名 `.ipa`，使用 SideStore 自签安装。

发布正式版本后，也可以直接在 SideStore 里添加软件源获取更新：

```
https://raw.githubusercontent.com/wzyzy0v0/Melo-iOS/main/source.json
```

- 需要 iOS 27 及以上系统。
- 签名时请保留小组件扩展和 `group.com.wzyzy0v0.melo` 共享权限，桌面小组件才会正常同步。
- 覆盖升级会保留本地音乐、歌单、音源脚本、歌词偏移与登录状态。
- 桌面图标提供浅色、深色与染色三套外观，跟随 iOS 主屏设置自动切换。

## 做了什么

### 界面与系统习惯
- 原生 SwiftUI 液态玻璃交互，支持自定义底部标签页顺序、歌单置顶与文件夹整理、沉浸模式、横屏双栏歌词与 iPad 分栏布局。
- 封面动态取色背景搭载 Metal GPU 流体着色器，内置**流光丝绸 / 极光丝带 / 柔和流云 / 关闭**几种效果，播放时自然流动，暂停后缓缓静止，并遵循「减弱动态效果」系统设置。
- 接入系统锁屏与控制中心媒体控制、AirPlay 输出设备切换以及 2×2 全幅封面桌面小组件（适配浅色、深色、透明与染色主屏）。
- 完整支持与 Windows 桌面端 [Melo](https://github.com/wzyzy0v0/Melo-Music) 互通的 `schemaVersion: 1` JSON 换机备份导入导出。

### 播放页、歌词与评论
- **音质与详情**：点击播放页音质徽章弹出当前流或本地文件的真实规格（格式、位深、采样率与当前生效音源），在线补位时清晰标明 `LX · ...` 来源。
- **播放器三点菜单**：内置**切换音源**（自动 / 网易云官方 / 指定 LX 脚本并显示可用性状态，失效自动跳过回退）、**切换歌词源**（自动优选多源打分 / 网易云 / 网易云仅原文 / QQ / 酷狗 / LRCLIB）以及**背景动效**即时切换。
- **歌曲评论区**：底部控制栏集成评论入口并实时显示评论数（1 万以下显示具体数字，1 万以上显示 `Xw+`），支持精彩热评、最新评论、引用回复与分页加载。
- **逐字与多源歌词**：并发竞速拉取网易云（含 `yrc` 逐字）、QQ、酷狗与 LRCLIB 歌词——最快返回的先上屏，后台完成打分优选后无感升级到更佳/逐字版本；支持按歌曲独立记忆时间轴微调（±0.1s / ±0.5s / 重置）与本地 `.lrc` 导入。
- **智能切歌与缓存**：支持 AutoMix 智能衔接、在线听歌自动本地缓存与统一缓存空间管理。

### 支持的音乐来源
- **本地无损音乐**：支持 FLAC、WAV、ALAC、MP3、M4A、OGG 等格式，通过「文件」App 或隔空投送导入，自动解析内嵌标签与封面。
- **网易云音乐与云盘**：内置网页登录（凭证仅存于系统钥匙串），同步个人歌单、每日推荐、喜爱歌曲与「我的音乐云盘」，云盘以原生歌单形式融入资料库。
- **LX 自定义音源与多源搜索**：端内 JavaScriptCore 沙箱兼容洛雪音源脚本协议（`.js` / 在线 URL / 直接粘贴），支持脚本**可用性体检与不可用自动跳过**，动态识别脚本声明的全部平台（网易云 / QQ / 酷我 / 酷狗 / 咪咕 / 汽水等）；搜索页可直接切换不同 LX 脚本与对应平台并直连播放。

## 从源码构建

需要 macOS、Xcode 27 与 XcodeGen：

```bash
brew install xcodegen
xcodegen generate
open NeoMusic.xcodeproj
```

## 致谢

Melo iOS 用到了下面这些开源项目，也参考了不少前辈的设计思路，非常感谢各位作者：

- [NeoMusic](https://github.com/Fab1e2000/NeoMusic) — 原生播放体验、本地无损解码与 AutoMix 实现（GPL-3.0）
- [FrontAM](https://github.com/Fab1e2000/FrontAM) — 原生仿 Apple Music 界面组件
- [Melo](https://github.com/wzyzy0v0/Melo-Music) — 桌面端多源音乐播放器与跨端 JSON 备份互通
- [LX Music](https://github.com/lyswhut/lx-music-desktop) — 自定义音源脚本协议参考
- [LRCLIB](https://github.com/tranxuanthang/lrclib) — 开放歌词库
- [FFmpeg](https://ffmpeg.org/) / [TagLib](https://taglib.org/) / [Nuke](https://github.com/kean/Nuke) — 音频解码、标签解析与封面缓存
- [LNPopupUI](https://github.com/LeoNatan/LNPopupUI) — 迷你播放条与全屏弹出转场
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) / [SideStore](https://github.com/SideStore/SideStore) — 工程生成与自签安装

## 免责声明与隐私说明

Melo iOS 是个人开发的非官方开源音乐播放器，与网易云音乐等平台及唱片公司无隶属、合作或授权关系，文中名称与商标归其权利方所有，仅用于说明兼容的音乐来源。本项目通过 SideStore 自签安装，非 App Store 官方分发。

- **隐私（最小必要、本地优先）**：本项目不设开发者服务器，不收集、不上传你的个人信息，不含统计、广告与追踪。网易云登录凭证仅存于系统钥匙串，用于以你本人账号同步歌单与云盘；本地音乐、歌单、播放记录与缓存只存设备本地，删除 App 即清除。
- **第三方服务**：播放、歌词、评论等数据来自你登录的平台及 LRCLIB 等第三方接口，适用其各自的用户协议与隐私政策；接口变更可能导致功能不可用。
- **著作权与音源**：本项目不提供、不存储任何音乐文件与解锁服务。LX 自定义音源脚本由你自行导入，其来源与合法性由你负责；请仅播放你有权收听的内容，不得用于侵权传播。
- **无担保与责任限制**：本项目按「现状」提供，**不保证无故障、不保证适用于特定用途**（许可证中的无担保与责任限制条款以英文原文为准）；因使用本项目产生的一般损失，开发者不承担责任。本说明不排除法律规定不得排除的责任（如故意或重大过失造成的人身、财产损害）。
- **未成年人**：未满 14 周岁的未成年人请在监护人指导下使用；如监护人认为本项目处理了未成年人的个人信息，可通过 GitHub Issues 联系删除。
- **权利联系**：如权利方认为本项目侵犯其合法权益，请通过本仓库 GitHub Issues 联系，开发者将及时核实并处理。

## License

[GNU AGPL-3.0](./LICENSE)
