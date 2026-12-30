# 工作区管理器 Pro (WorkspaceManager Pro)

<p>
  <strong>简体中文</strong> | <a href="README.en.md">English</a>
</p>

**把分散在各处的文件按“工作区”管起来，1 秒搜到，直接交给 AI 读懂。**

一款专为 macOS 打造的高效文件工作区管理与 **AI 知识助手**（支持 macOS 13.0+，原生兼容 Apple Silicon 与 Intel 芯片）。它只记录文件与工作区的关联，**绝不擅自移动或破坏你的磁盘原文件**。

---

## 立即下载

- 前往 **[GitHub Releases 下载最新 `.dmg` 安装包](https://github.com/poplarch/workspace-manager-pro/releases/latest)**，打开后拖入「应用程序」即可使用。
- 首次打开若系统提示无法验证开发者，前往 **系统设置 → 隐私与安全性 → 仍要打开** 即可正常启动。

---

## 5 大核心亮点

### 1. 工作区管理：像浏览器书签一样整理文件
- **零侵入原文件**：把散落桌面、下载目录、项目文件夹里的文档放进同一个工作区，仅保存关联关系；按 `⌫` 移除记录不会删除原文件，误删随时 `⌘Z` 撤销。右键「移到废纸篓」才会删除磁盘文件，并同步所有工作区列表，`⌘Z` 可从废纸篓还原。
- **Finder 原生手感**：常用工作区可置顶与拖拽排序，支持为文件添加备注、快速修复失效路径、`⌥↩` 直接重命名磁盘原文件，**双击表头分隔线自适应列宽**，悬停行右侧即现高对比快捷按钮（预览 / 访达 / AI 分析），选中后按 `Space` 快速预览。

### 2. 1 秒搜到文件：支持拼音、首字母与精准筛选
- **打开即搜**：在文件列表中直接打字就能即时过滤，支持中文全拼与首字母（如输入 `tjbg` 找到“体检报告”）。
- **常用组合条件**：
  - `ext:pdf` 或 `ext:doc,wps`：只看指定类型文件
  - `all:关键词`：跨全部工作区一次性查找
  - 空格（同时满足）、`|`（满足其一）、`!`（排除关键词）

### 3. 最近历史归档：刚处理过的文件顺手归类
- 自动聚合近期活动文档（不足上限时自动放宽时间窗口补齐），按「最近活动」时间排序，并提供 **`文档` / `媒体` / `代码` / `全部`** 轻量分类切换（默认仅看文档）。
- 拖动文件到左侧工作区栏即可归档，或按 `⌘S` 自动根据文件名/关键词智能命名并保存为新工作区；也支持一键恢复最近使用过的 Word / Excel / PPT / PDF。

### 4. 原生 AI 助手（Gemini 与 Grok）：拖入文档直接聊
- **随时随地提问**：既可在主窗口多会话深入分析，也能用全局快捷键 `Ctrl+Alt+Space` 随时呼出 **Quick Chat 独立浮窗**，不打断当前工作。对话栏可切换 Gemini / Grok、模型和思考深度。
- **轻松喂给 AI 上下文**：支持将文件/图片拖放到会话窗口**任意位置**，或 `⌘V` 直接粘贴截图；点击 `+ 工作区文件` 可跨工作区批量挑选文档。图片和 PDF 会随当前供应商发送。
- **网页先在右侧看**：回答和参考来源里的链接在主窗口右侧打开，默认手机版，可切换桌面版，也可在系统浏览器打开。打开预览时对话区会让出宽度。
- **长对话快速回顾**：消息区左侧提供**提问圆点导航栏**。切换历史会话时，未变化的消息不会重复解析。已有对话跨供应商切换时，可选择附上摘要再交接。
- **全局搜索、正文查找与 7 天回收站**：按 `⌘K` 全局检索所有 AI 会话标题、正文与附件并直达首处命中；在会话内按 `⌘F` 进行 `1/N` 橙色焦点高亮定位；删除会话进入保留 7 天的「最近删除」列表，支持 `⌘Z` 一键撤销恢复。
- **专业内容与续问**：支持流程图、数学公式、代码高亮、视频浮窗播放，以及每次回答后的「猜你想问」。Gemini 与 Grok 的密钥保存在登录钥匙串，不写入会话文件。应用内置 **GitHub Releases 自动检查更新**，发现新版本可一键下载覆盖安装。

### 5. 双主题与全键盘效率
- **流畅桌面体验**：内置 **Antigravity 风格侧栏悬浮卡片**（滑过相邻会话/工作区瞬切详情）、**统一 macOS 设置风格弹窗**与**双击顶栏最大化/还原**；支持记住窗口尺寸与位置、启动后自动恢复，并提供 `350ms` 响应的精简提示与右键菜单快捷键。
- **双主题与全键盘效率**：内置 **GitHub 浅色** 与 **JetBrains IDEA 深色** 主题，支持跟随系统或按时间段自动切换，界面字号（12~20px）实时可调。
- **长按 `⌘` 提示角标**：按住 `⌘` 自动浮现 `⌘1~⌘9`（快速切换工作区或 AI 会话）与 `⌘N` 新建提示；全局热键 `Ctrl+Cmd+W` 随时呼出或隐藏主窗口。

---

## 界面预览

### 工作区管理（浅色 / 深色）
<p align="center">
  <img src="docs/screenshots/workspace-light.jpg" width="49%" alt="工作区管理 - GitHub 浅色" />
  <img src="docs/screenshots/workspace-dark.jpg" width="49%" alt="工作区管理 - IDEA 深色" />
</p>

### 最近历史与一键归档
<p align="center">
  <img src="docs/screenshots/history-light.jpg" width="49%" alt="最近历史 - GitHub 浅色" />
  <img src="docs/screenshots/history-dark.jpg" width="49%" alt="最近历史 - IDEA 深色" />
</p>

### AI 知识助手（长对话导航 + 富媒体渲染）
<p align="center">
  <img src="docs/screenshots/ai-light.jpg" width="49%" alt="AI 助手 - GitHub 浅色" />
  <img src="docs/screenshots/ai-dark.jpg" width="49%" alt="AI 助手 - IDEA 深色" />
</p>

### 偏好设置中心
<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="49%" alt="设置 - 外观与主题" />
  <img src="docs/screenshots/settings-session.jpg" width="49%" alt="设置 - 会话与恢复" />
</p>
<p align="center">
  <img src="docs/screenshots/settings-system.jpg" width="49%" alt="设置 - 系统与热键" />
  <img src="docs/screenshots/settings-ai.png" width="49%" alt="设置 - AI 与模型" />
</p>

---

## 常用快捷键速查

| 场景 | 快捷键 | 说明 |
| :--- | :--- | :--- |
| **全局唤醒** | `Ctrl+Cmd+W` | 呼出 / 隐藏主窗口（可在设置修改） |
| | `Ctrl+Alt+Space` | 呼出 Quick Chat 快速提问浮窗（可在设置修改） |
| | 双击顶栏空白处 | 最大化 / 还原主窗口 |
| **页面与切换** | `⌃Tab` / `⇧⌘1~3` | 切换「工作区管理 / 最近历史 / AI 助手」 |
| | `⌘1 ~ ⌘9` | 快速切换第 1~9 个工作区或 AI 会话（长按 `⌘` 显示提示） |
| | `↑ / ↓` | 切换工作区或 AI 会话（AI 输入框内可用 `⌥⌘↑/↓`） |
| **文件与检索** | `⌘F` / 直接打字 | 搜索或即时过滤文件（支持拼音、首字母、`ext:`、`all:`） |
| | `Space` / `↩` / `⌘↩` | 快速预览 / 打开文件 / 在访达中显示 |
| | `⌘C` / `⇧⌘C` | 复制文件 / 复制路径 |
| | 双击列分隔线 | 自动适应列宽 |
| | `⌘S` / `⌫` / `⌘Z` | 智能保存为新工作区 / 移除记录 / 撤销 |
| **AI 对话** | `↩` / `⇧↩` | 发送消息 / 换行 |
| | `⌘K` / `⌘F` | 全局搜索 AI 会话 / 在当前会话正文中查找（`Esc` 关闭） |
| | `⌘Z` | 撤销刚删除的 AI 会话（从 7 天「最近删除」恢复） |
| | `⌘V` / 拖放 | 粘贴或拖放图片/文件作为对话附件 |
| | 点击链接 | 在右侧预览网页（Esc 关闭预览） |
| | `⌘ + 点击建议` | 直接发送「猜你想问」推荐问题（普通点击填入编辑） |

更多快捷键可在应用内按 `⌘?` 打开帮助面板查看。

---

<details>
<summary>开发者本地构建与自动化发包说明（点击展开）</summary>

需要 macOS 13+ 与 Xcode Command Line Tools（Swift 5.9+）：

```bash
# 运行全部 13 组自动化测试与回归门禁
swift run --build-system native WorkspaceManagerCoreTestRunner

# 构建 Universal Binary (.app + .dmg)
bash scripts/build_universal.sh
```

构建产物位于 `dist/` 目录，推送 `v*` 标签会自动触发 `.github/workflows/release.yml` 编译并发布 GitHub Release。

</details>
