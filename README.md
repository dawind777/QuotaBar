# Grok Bar

极简 macOS 菜单栏胶囊，实时显示 SuperGrok / Grok Build、ChatGPT / Codex、Gemini 的**已用额度百分比**。

![macOS menu bar](https://img.shields.io/badge/macOS-12%2B-black) ![Swift](https://img.shields.io/badge/Swift-AppKit-orange)

## 功能

- 顶栏一颗胶囊：Grok / Codex / Gemini、短进度条、百分比和刷新按钮。菜单栏里不加产品标志
- 点胶囊 → 用量卡片：各窗口用量、重置时间、分产品明细。macOS 26 及以上使用液态玻璃，更早的系统用半透明材质
- 卡片上只有 Grok、ChatGPT / Codex、Gemini 三个主标题带标志，使用 Remix Icon 的 line 图标；下面的产品明细不加标志
- 卡片底部是更新时间和 **刷新** / **用量页** / **退出**，中间没有分割线
- 点右侧刷新 → ease-in-out 旋转两圈并拉取最新数据
- 鼠标悬停刷新按钮 → 圆形按钮高亮
- 只读额度接口 / 官方 CLI 用量命令，**不走推理，不消耗对话额度**
- Grok：浏览器 OAuth 登录；本机已有 `~/.grok/auth.json` 时自动复用
- Codex：复用本机 ChatGPT / Codex 登录（`codex app-server` 或 `~/.codex/auth.json`）
- Gemini：读取 Chrome 或 Safari 里已登录的 Gemini 会话，显示 5 小时和每周用量
- **从不读写钥匙串**；无 Dock 图标

## 安装

需要 macOS 12+ 与 Xcode Command Line Tools。

```bash
git clone https://github.com/dawind777/Grok-Bar.git
cd Grok-Bar
make install
open ~/Applications/Grok\ Usage\ Bar.app
```

或本地开发：

```bash
make run
```

## 使用

1. Grok：点顶栏胶囊 → **登录 Grok…**，在浏览器完成 xAI 登录授权
2. Codex：先在 ChatGPT / Codex 里登录；本机已登录时会自动显示
3. Gemini：点 **登录 Gemini…**，在默认浏览器打开 Google 登录页，完成登录后刷新
4. 顶栏显示各家已用百分比（绿 / 橙 / 红）；某一家未登录时显示 `—`
5. 默认约每 5 分钟自动刷新；也可点右侧刷新按钮或卡片底部的 **刷新**
6. 界面跟随系统语言：简体中文或英文

读取 Gemini 用量时，macOS 会询问是否允许控制浏览器。若使用 Chrome，还需要在 Chrome 的开发者菜单里打开 **Allow JavaScript from Apple Events**。

## 数据从哪来

Grok：

```
GET https://cli-chat-proxy.grok.com/v1/billing?format=credits
```

读取 `config.creditUsagePercent`（周额度已用百分比）和重置时间。这是计费查询，不是聊天 / Agent 调用。

ChatGPT / Codex：优先走本机 `codex app-server` 的 `account/rateLimits/read`；没有 CLI 时再读 `~/.codex/auth.json`，请求 `GET https://chatgpt.com/backend-api/wham/usage`。

Gemini：在已登录的 Chrome 或 Safari 页面里读取 `https://gemini.google.com/usage` 的 5 小时和每周已用百分比，以及重置时间。不读取浏览器保存的登录密钥。

## 卸载

```bash
make uninstall
```

登录态只存在：

```
~/Library/Application Support/GrokUsageBar/session.json
```

文件权限 `600`。若以前弹过钥匙串授权，可在「钥匙串访问」里删掉 `com.local.grok-usage-bar.session`，之后不会再出现。

## License

MIT

用量卡片里的产品标志来自 [Remix Icon](https://remixicon.com)，按 Remix Icon License v1.0 仅用于标识对应产品。许可见 `Resources/Icons/LICENSE.txt`。
