# Nodyssey for HarmonyOS

> **Fork / 原版仓库声明**：本项目为 [NodeSeek](https://www.nodeseek.com/) 社区的 HarmonyOS NEXT (API 20) 原生 ArkTS / ArkUI 移植版，核心协议、交互与功能架构移植/参考自原版开源仓库 [**`5151561/nodyssey`**](https://github.com/5151561/nodyssey)。

## Phase 1 已实现能力

- **浏览与信息流**：版块切换（`/api/content/list-categories` + 离线兜底）、最新回复 / 最新发帖排序、下拉刷新与无限分页、SQLite 本地缓存、已读标记与新回复数角标
- **原生帖子阅读**：纯 ArkTS 解析 HTML + `<script id="temp-script">` base64 `__config__`，原生 ArkUI 渲染段落、标题、链接、图片（全屏缩放画廊）、表情贴图、代码块复制、引用与 `@用户 #楼层` 一键跳楼、折叠 `<details>`、`nsk-magic-tabs`、横向滚动表格与实时投票（`x-dynamic-sign` SHA-1 签名）
- **互动与发帖**：赞同 / 加鸡腿（-1🍗 二次确认）/ 反对（-2🍗 二次确认）、收藏开关、楼层回复与编辑评论（本地草稿）、跳页与「上次阅读」原位返回；原生发帖与编辑主题（版块、阅读权限 `公开 / Lv1..N / 私有`、Markdown 工具栏、表情与实时预览）
- **会话与 Cloudflare 过盾**：ArkWeb 与 `@ohos.net.http` 共享 `WebCookieManager` Cookie；运行期自动采集真实 ArkWeb UA（严禁覆写 WebView UA，避免 Cloudflare Turnstile 死循环）；自动剥离 `sortBy` Cookie 并同步 `colorscheme` Cookie
- **搜索**：远程帖子搜索（版块筛选、排序、2 秒节流门禁）、远程用户搜索、本地缓存搜索与最近搜索记录
- **通知与私信**：合并去重 `@我` 与 `回复主题` 的「互动」列表（支持一键跳楼与全部已读）、私信会话列表（置顶「系统通知」与 Markdown 单行摘要）、原生 Markdown 私信聊天（复制/引用/发送）
- **我的与成长**：等级进度条（`rank² × 100`）、鸡腿/星辰余额、今日四项额度、每日签到（随机手气 / 固定 +5 鸡腿）与今日签到榜、公开用户空间（Markdown Readme / 关注取关 / 主题 / 评论）、收藏夹与浏览历史
- **HarmonyOS 原生适配**：自动/浅色/深色主题、字号缩放、手机底栏 + 折叠屏/平板左侧 `NavigationRail` 与双栏分屏布局、Deep Link 站内跳转

## 本地构建

环境：DevEco Studio 26.0.x + HarmonyOS SDK 6.0.0 (API 20)。

### 构建无签名调试包（CLI）

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-unsigned-hap.ps1
```

产物输出至 `dist\nodyssey-harmony-unsigned.hap`。

### 真机签名安装

1. 复制 `build-profile.template.json5` 为 `build-profile.local.json5`，并在 DevEco Studio 中配置签名（或填入本地签名配置）；
2. 连接开启调试的 HarmonyOS 设备，运行：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-and-install.ps1
```

## 许可

参照上游项目协议，采用 [GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)。本客户端与 NodeSeek 官方无关，请求频率保持克制，不存储或上传任何 Cookie / 凭据。
