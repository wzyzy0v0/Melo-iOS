# 免责声明与使用协议 (Disclaimer & Terms of Use)

**最后更新日期：2026 年 12 月**

欢迎使用开源 iOS 音乐播放器 **Melo**（以下简称“本软件”或“本项目”）。本软件基于 [GNU AGPL-3.0](./LICENSE) 开源许可证发布。在您下载、安装、编译、运行或以任何方式使用本软件前，请完整阅读并充分理解以下条款。**一旦您开始使用本软件，即视为您已阅读、理解并同意本声明的全部内容；如您不同意其中任何条款，请立即停止使用并卸载、删除本软件。**

---

### 一、项目定位与非营利声明
1. 本软件仅为个人开发者用于学习 iOS 客户端技术（SwiftUI / Swift 6 / AVFoundation / FFmpegAudio / Metal / WidgetKit）及管理个人本地无损曲库的开源工具。
2. 本项目免费开源发布于 GitHub，**不以营利为目的，不接受任何形式的捐赠、打赏、商业合作、广告植入或付费推广**。任何个人或机构在基于 GNU AGPL-3.0 对本项目进行修改或二次分发时，必须完整公开修改后的源代码并保留原始版权声明与本免责声明，**严禁冒充官方、隐瞒源码进行闭源商用或欺诈性付费倒卖**。

### 二、零版权内容托管与中立工具定位
3. 本软件的源代码、安装包（`.ipa`）及运行环境中**均不包含、不内置、不存储、不托管、不分发任何受版权保护的音频文件、歌词数据、专辑封面或第三方音源解析脚本**。
4. 本软件不架设任何公共音乐中转或破解服务器，不包含任何绕过数字版权管理（DRM）、付费墙或平台访问控制的逻辑。
5. 您通过本软件播放的本地音乐均来自您个人设备上的本地文件；您通过本软件访问的任何在线内容均直接来自第三方平台或您自行导入的扩展脚本，其版权完全归原著作权人及对应服务方所有。

### 三、第三方平台账号与数据安全
6. 本软件提供的第三方音乐平台接入功能（包括但不限于网易云音乐）**仅在用户本机直接对接对应平台的公开接口，且仅作用于用户自有账号**，用于方便用户浏览和管理个人已授权的歌单、云盘与资料库，不提供任何形式的内容分发、转存或账号共享服务。
7. 登录过程中产生的 Cookie、Token 等鉴权凭证仅保存在您设备本地的系统钥匙串（Keychain）中，绝不会上传至开发者或任何第三方服务器。因调用第三方平台接口可能触发的限流、风控、接口变更或账号异常，由用户自行评估并承担责任。

### 四、非官方隶属与商标声明 (Non-Affiliation)
8. 本项目为独立开源项目，与 Apple Inc.、网易云音乐（杭州网易云音乐科技有限公司）、QQ 音乐（腾讯音乐娱乐集团）、酷我音乐、LRCLIB 或其他任何音乐服务商及硬件厂商**无任何隶属、官方授权、合作或赞助关系**。界面及文档中提及的第三方名称、标识与商标均归其各自权利人所有。

### 五、自定义音源脚本（LX 兼容沙箱）免责
9. 本软件实现的 LX 自定义音源模块仅为遵循公开事件接口规范（`globalThis.lx`）的通用脚本运行环境（JavaScriptCore 端内沙箱），**软件本身不自带任何音源脚本，亦不提供、不推荐、不维护、不审核任何第三方脚本仓库或下载链接**。
10. 用户自行获取、粘贴或导入的任何第三方脚本，其合法性、版权合规性、安全性以及运行所产生的一切后果，均由脚本作者及导入使用的用户自行承担，与本项目开发者无任何关联。

### 六、本地下载、缓存与版权数据清理
11. 本软件提供的在线音频自动缓存、歌词缓存与封面缓存功能，仅限用于用户个人已获得合法授权的离线回放与系统媒体控制展示。
12. **请尊重音乐创作者与版权方的合法权益，积极支持正版音乐服务。** 若您因学习测试通过本软件缓存或下载了任何受版权保护的音频或歌词文件，请务必于 **24 小时内彻底删除**，严禁二次上传、传播或用于商业用途。

### 七、隐私保护与零遥测承诺
13. 本软件遵循“本地优先、零数据收集”原则，不植入任何统计 SDK、用户行为追踪、广告投放或后台静默上报代码。诊断日志导出功能仅在用户主动操作时生成最近 15 分钟的脱敏运行记录，不包含登录凭证、手机号或歌名等隐私信息。

### 八、地域合规与责任限制
14. 用户在使用本软件时须严格遵守《中华人民共和国著作权法》《信息网络传播权保护条例》《中华人民共和国反不正当竞争法》《中华人民共和国网络安全法》及所在国家或地区的相关法律法规与第三方平台用户协议。**严禁利用本软件搭建面向不特定公众的音乐传播或代理服务，严禁用于批量恶意抓取或任何破坏商业平台正常经营秩序的行为**；若当地法律法规限制或禁止使用此类工具，请勿下载或使用本软件。
15. 本软件按**“现状 (AS IS)”**提供，不附带任何明示或暗示的适用性、可用性、持续维护、不侵权或无缺陷担保。在适用法律允许的最大范围内，开发者及项目贡献者均不对因使用或无法使用本软件、第三方接口变更、导入第三方脚本所导致的任何直接、间接、附带或衍生损失承担任何责任。

### 九、侵权通知与下架响应 (Notice & Takedown / DMCA)
16. 本项目高度重视知识产权保护。如任何版权方或权利人认为本项目的源代码、文档或功能模块无意中侵犯了您的合法权益，请携带有效权属证明与具体定位信息，通过本仓库的 [GitHub Issues](https://github.com/wzyzy0v0/Melo-iOS/issues) 联系仓库维护者；我们将在核实后的第一时间配合移除、修改或下架相关内容。

---

## English Summary (Disclaimer & DMCA Notice)

- **Open-Source & Non-Commercial**: Melo iOS is a free, open-source music player licensed under **GNU AGPL-3.0** for personal library management and educational exploration. It accepts no donations, sponsorships, or advertisements. Any redistribution must comply with AGPL-3.0 and retain full source code and this disclaimer.
- **No Content Hosting or Distribution**: Melo iOS does **not** host, store, bundle, or distribute any copyrighted audio files, lyrics, cover art, or third-party music source scripts, nor does it circumvent DRM or paywalls.
- **User-Owned Accounts & Local-Only Operation**: Online integrations operate locally on the user's device solely against the user's own accounts. Credentials are stored locally in the iOS Keychain with zero telemetry.
- **Non-Affiliation**: Melo iOS is not affiliated with, endorsed by, or sponsored by Apple Inc., NetEase Cloud Music, QQ Music, Kuwo Music, or any other music service provider. All trademarks belong to their respective owners.
- **Third-Party Scripts**: Custom LX-compatible scripts are supplied solely by users; Melo iOS provides no scripts and assumes no responsibility for them.
- **DMCA / Takedown**: If you are a rights holder and believe any part of this repository infringes your rights, please open a GitHub Issue with ownership proof and specific details. Verified requests will be addressed promptly.
