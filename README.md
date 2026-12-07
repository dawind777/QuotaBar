# Grok Bar

极简 macOS 菜单栏胶囊，实时显示 SuperGrok / Grok Build **本周已用额度百分比**。

![macOS menu bar](https://img.shields.io/badge/macOS-12%2B-black) ![Swift](https://img.shields.io/badge/Swift-AppKit-orange)

## 功能

- 顶栏一颗胶囊：进度条 + 百分比 + 刷新按钮
- 点进度条 / 百分比 → 下拉菜单（用量、重置时间、分产品明细）
- 点右侧刷新 → ease-in-out 旋转两圈并拉取最新数据
- 鼠标悬停刷新按钮 → 圆形按钮高亮（不会出现系统大胶囊按压高亮）
- 只读计费接口轮询，**不走推理，不消耗 Grok Build 用量**
- 浏览器 OAuth 登录；本机已有 `~/.grok/auth.json` 时自动复用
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

1. 点顶栏胶囊 → **Sign In…**
2. 浏览器完成 xAI 登录授权
3. 顶栏显示用量百分比（绿 / 橙 / 红）
4. 默认约每 5 分钟自动刷新；也可点右侧刷新按钮或菜单里的 **Refresh**

## 数据从哪来

```
GET https://cli-chat-proxy.grok.com/v1/billing?format=credits
```

读取 `config.creditUsagePercent`（周额度已用百分比）和重置时间。这是计费查询，不是聊天 / Agent 调用。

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
