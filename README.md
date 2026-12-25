# Melo iOS

基于 **Swift 6 + SwiftUI / UIKit + FrontAM** 构建的原生 iOS 27 多源音乐播放器，延续桌面端 [Melo-Music](https://github.com/wzyzy0v0/Melo-Music) 的多源与跨端互通理念。

## 功能概览（v0.1.0 首版底座）

- **仿 Apple Music 原生界面**：接入 `FrontAM`（`0.4.4+`），包含首页 / 资料库 / 搜索多 Tab、独立导航栈、悬浮迷你播放条、封面 Zoom 转场、Metal 播放器背景与逐行歌词页面。
- **多源音乐引擎**：
  - **本地无损**：在「文件 → 我的 iPhone → Melo → Music」放入 FLAC / M4A / ALAC / MP3 / WAV / AIFF 即可扫描；支持内嵌封面与同目录 `cover.*` / `folder.*`。
  - **网易云音乐**：内置官网 `WKWebView` 登录（凭据存入 Keychain），支持资料读取、歌单同步、每日推荐、搜索与直链播放。
  - **LX 自定义音源脚本**：使用原生 `JavaScriptCore` + `CryptoKit` + `URLSession` 运行兼容 `lx-music-desktop` v2 协议的 `.js` 脚本，支持音质自动降级重试（`flac24bit → flac → 320k → 128k`）。
- **逐字与多源歌词**：优先本地同名 `.lrc` → 网易云 `yrc/lrc + tlyric` → LRCLIB 开放歌词库兜底，并支持按歌曲微调歌词时间偏移。
- **双 Deck Crossfade 与响度均衡**：支持等功率交叉淡入淡出过渡及 `PlayerVisualHandoff` 封面/进度无缝交接。
- **桌面端互通备份**：兼容 `Melo-Music` 导出的 `schemaVersion: 1` JSON 换机备份文件。
- **锁屏 / 灵动岛 / 2×2 桌面小组件**：通过 App Group `group.com.wzyzy0v0.melo` 同步当前播放封面与状态。

## 构建与安装

- 在 Windows 上开发代码后，推送至 GitHub 触发 `.github/workflows/ios.yml`（`macos-26` runner + Xcode 27.1+）。
- CI 会自动运行 `scripts/verify_project.py`、`xcodegen generate`、编译 Release 未签名 Archive、保留 App Group 权限并打包 `Melo-unsigned.ipa`。
- 在 iPhone（iOS 27+）上通过 SideStore 导入 `source.json` 或直接安装 `Melo.ipa`。

## 本地静态校验

```powershell
python scripts/verify_project.py
```

## 许可

本项目采用 **GNU AGPL-3.0** 协议开源，第三方组件声明见 [NOTICE](./NOTICE)。
