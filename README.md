<div align="center">

# QuotaBar

**A minimalist macOS menu bar capsule for your AI usage quotas.**  
See Grok, ChatGPT / Codex, and Gemini at a glance — without opening a browser tab or burning a single prompt.

[English](README.md) · [简体中文](README.zh-CN.md) · [Website](https://crescentarc.cc/)

![macOS 12+](https://img.shields.io/badge/macOS-12%2B-black?style=flat-square) ![Swift AppKit](https://img.shields.io/badge/Swift-AppKit-orange?style=flat-square) ![MIT License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

</div>

---

## Why QuotaBar?

If you bounce between **Grok**, **ChatGPT / Codex**, and **Gemini** all day, hitting a rate limit mid-flow is frustrating — and checking three different dashboards just to see how much quota you have left breaks focus.

**QuotaBar** sits quietly in your macOS menu bar as a compact, translucent capsule with color-coded progress rings. Click it whenever you want the full breakdown, and forget about it the rest of the time.

## Highlights

- **At-a-glance menu bar capsule** — Compact progress rings with centered usage percentages (green / orange / red), tucked neatly into your menu bar with no Dock icon.
- **Liquid Glass usage panel** — Click the capsule for a centered card view showing every quota window, reset countdown, and plan tier. Uses native Liquid Glass on macOS 26+ and translucent materials on earlier releases.
- **Customizable & lightweight** — Toggle which providers to show, configure auto-refresh intervals (`1 / 5 / 15 / 30 min`), switch between **English** and **简体中文** on the fly, and check for one-click updates via GitHub Releases.
- **Zero quota burned** — Only queries read-only billing / usage endpoints or local CLI rate limits. Never sends chat messages or inference requests.
- **Silent by design** — Grok uses standard browser OAuth, Codex reuses your local login, and Gemini runs silently in an isolated in-app `WKWebView` after a one-time sign-in (no browser tab flashing, no Apple Events automation permissions required).

## Install

**Option 1 — Download directly (Recommended)**  
Download `QuotaBar.zip` from [GitHub Releases](https://github.com/dawind777/QuotaBar/releases/latest), unzip it, and move `QuotaBar.app` into `/Applications` or `~/Applications`.

**Option 2 — Build from source**  
Requires **macOS 12+** and Xcode Command Line Tools.

```bash
git clone https://github.com/dawind777/QuotaBar.git
cd QuotaBar
make install
open ~/Applications/QuotaBar.app
```

Or run directly from the build folder during development:

```bash
make run
```

## Getting Started

1. **Grok** — Click the capsule → **Sign in to Grok…** to authorize via xAI OAuth in your browser. If `~/.grok/auth.json` already exists on your Mac, QuotaBar reuses it automatically.
2. **ChatGPT / Codex** — Works automatically if you are already signed in to Codex CLI (`codex app-server` or `~/.codex/auth.json`).
3. **Gemini** — Click **Sign in to Gemini…** to sign in once directly on `accounts.google.com` inside the built-in window. After that, all refreshes happen silently in the background.
4. **Settings** — Click **Settings** at the bottom of the panel to toggle providers, adjust auto-refresh, switch languages, or check for updates.

## Privacy & Security

QuotaBar is built to be local-first and fully auditable:

- **Direct connections only** — Every request goes straight to official endpoints (`cli-chat-proxy.grok.com`, `chatgpt.com`, `gemini.google.com`). There is no intermediary server and no telemetry.
- **No Keychain access** — QuotaBar never reads or writes your macOS Keychain, and never touches cookies from Chrome or Safari.
- **Transparent Gemini sign-in** — Because Google does not offer a public OAuth API for consumer Gemini web quotas, QuotaBar uses a native macOS `WKWebView` pointing directly to `accounts.google.com` (the current domain is always displayed at the top of the window). QuotaBar never monitors, logs, or stores your password; session state stays strictly inside Apple's local `WKWebsiteDataStore`.
- **Minimal local storage** — Grok's OAuth token is saved at `~/Library/Application Support/QuotaBar/session.json` with `600` file permissions.

## Uninstall

```bash
make uninstall
```

## Contributors & License

- **dawind777** — Creator & Maintainer ([CrescentArc](https://crescentarc.cc/))
- **Antigravity** — AI Pair Programmer & Contributor

MIT © [CrescentArc](https://crescentarc.cc/)

Provider icons in the usage cards are from [Remix Icon](https://remixicon.com) under the Remix Icon License v1.0 (see `Resources/Icons/LICENSE.txt`).
