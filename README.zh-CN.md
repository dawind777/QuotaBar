<div align="center">

# QuotaBar

**为你的 AI 额度而生，驻留在 macOS 菜单栏里的极简配额胶囊。**  
一眼看清 Grok、ChatGPT / Codex、Gemini 的实时用量——不切网页，不消耗任何对话额度。

[English](README.md) · [简体中文](README.zh-CN.md) · [官网](https://crescentarc.cc/)

![macOS 12+](https://img.shields.io/badge/macOS-12%2B-black?style=flat-square) ![Swift AppKit](https://img.shields.io/badge/Swift-AppKit-orange?style=flat-square) ![MIT License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

</div>

---

## 为什么做 QuotaBar？

如果你每天同时在用 **Grok**、**ChatGPT / Codex** 和 **Gemini**，最打断心流的瞬间莫过于写到一半突然撞上限额——而为了看一眼还剩多少，还得挨个打开三个网页。

**QuotaBar** 把这件事缩成菜单栏里一颗克制的半透明胶囊：平时只用精致的彩色圆环安静地告诉你当前进度，需要看明细时点一下即可展开，不占 Dock，不打扰视线。

## 核心特性

- **菜单栏圆环胶囊** — 进度圆环搭配居中数字（绿 / 橙 / 红分级提示），紧凑耐看，无 Dock 图标。
- **液态玻璃用量面板** — 点击胶囊居中弹出，完整展示各窗口用量、重置倒计时与当前套餐。macOS 26+ 采用原生液态玻璃质感，旧版系统自动适配半透明材质。
- **自由定制 & 一键更新** — 面板内随时自定义要显示的产品、开关自动刷新与间隔（`1 / 5 / 15 / 30 分钟`）、实时切换中英文界面，并支持通过 GitHub Releases 一键检查与更新。
- **纯只读，零消耗** — 仅调用官方只读计费接口或本地 CLI 配额命令，绝不触发模型推理，不消耗任何对话额度。
- **全程静默刷新** — Grok 走标准浏览器 OAuth，Codex 直接复用本机登录态，Gemini 通过内置独立 `WKWebView` 一次登录后全后台静默拉取，不再频繁闪现浏览器标签页，也无需开启浏览器自动化权限。

## 安装

**方式一：直接下载安装包（推荐）**  
前往 [GitHub Releases](https://github.com/dawind777/QuotaBar/releases/latest) 下载最新的 `QuotaBar.zip`，解压后将 `QuotaBar.app` 拖入「应用程序」文件夹即可使用。

**方式二：从源码编译**  
需要 **macOS 12+** 与 Xcode Command Line Tools。

```bash
git clone https://github.com/dawind777/QuotaBar.git
cd QuotaBar
make install
open ~/Applications/QuotaBar.app
```

本地开发调试可直接运行：

```bash
make run
```

## 快速上手

1. **Grok** — 点击顶栏胶囊 → **登录 Grok…**，在系统浏览器完成 xAI 授权即可；若本机已有 `~/.grok/auth.json` 会自动复用。
2. **ChatGPT / Codex** — 本机已登录 Codex CLI（`codex app-server` 或 `~/.codex/auth.json`）时自动识别显示。
3. **Gemini** — 点击 **登录 Gemini…**，在内置窗口直连 `accounts.google.com` 完成一次登录，之后所有刷新全部后台静默完成。
4. **个性化设置** — 点击面板底部的 **设置**，可按需增减显示的产品、调整自动刷新策略、切换中英文或检查更新。

## 隐私与安全

QuotaBar 坚持本地优先、源码透明、最小权限：

- **直连官方，无中转服务器** — 所有请求均直接发往官方接口（`cli-chat-proxy.grok.com`、`chatgpt.com`、`gemini.google.com`），无第三方服务器，无任何统计上报。
- **从不读写钥匙串** — 不访问 macOS 系统钥匙串，也不读取 Chrome 或 Safari 的任何 Cookie。
- **透明的 Gemini 内置登录** — 由于 Google 未向消费级 Gemini 网页版额度开放公开 OAuth API，为避免申请「控制主浏览器并执行 JS」的高危全局权限及频繁闪现标签页，QuotaBar 采用系统原生 `WKWebView` 直连 `accounts.google.com` 完成登录。窗口顶部会实时显示当前域名，应用**不会监听、记录或存储您的账号密码**；登录态仅保存在系统隔离的 `WKWebsiteDataStore` 中。
- **极简本地存储** — Grok 的 OAuth 登录态仅保存在 `~/Library/Application Support/QuotaBar/session.json`，文件权限为 `600`。

## 卸载

```bash
make uninstall
```

## 贡献者与许可

- **dawind777** — 作者与维护者（[CrescentArc](https://crescentarc.cc/)）
- **Antigravity** — AI 结对开发与贡献者

MIT © [CrescentArc](https://crescentarc.cc/)

用量卡片中的产品标志来自 [Remix Icon](https://remixicon.com)，遵循 Remix Icon License v1.0（详见 `Resources/Icons/LICENSE.txt`）。
