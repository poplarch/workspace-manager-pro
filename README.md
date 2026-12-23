# 工作区管理器 Pro (WorkspaceManagerMac)

基于 **SwiftUI + AppKit** 原生打造的 macOS 高效文件工作区管理、检索与 **AI 知识助手**（支持 macOS 13.0+，`arm64` + `x86_64` Universal Binary），数据与配置完全兼容 PyQt5 版工作区结构，零破坏原文件。

---

## 界面预览与功能说明

### 1. 工作区管理（GitHub 浅色 / JetBrains IDEA 深色）
左侧支持置顶图钉、组内拖拽排序、`⌘1~⌘9` 快捷切换与双场景右键菜单；右侧采用 macOS Finder 原生 `.inset` 斑马纹列表，统一冷灰蓝选中态，支持文件备注、磁盘原文件重命名与 `Space` 原生 Quick Look 预览。

<p align="center">
  <img src="docs/screenshots/workspace-light.jpg" width="49%" alt="工作区管理 - GitHub 浅色" />
  <img src="docs/screenshots/workspace-dark.jpg" width="49%" alt="工作区管理 - IDEA 深色" />
</p>

### 2. 最近历史与快速归档
自动聚合 Spotlight 近期文档并定时静默快照备份；支持 Everything 风格即时过滤、拖放文件自动弹出工作区栏、右键或 `⌘S` 语义化智能命名保存为新工作区，以及 Word → Excel → PPT → PDF 分类限流恢复（`⇧⌘R`）。

<p align="center">
  <img src="docs/screenshots/history-light.jpg" width="49%" alt="最近历史 - GitHub 浅色" />
  <img src="docs/screenshots/history-dark.jpg" width="49%" alt="最近历史 - IDEA 深色" />
</p>

### 3. 原生 AI 助手（Google Gemini + 富媒体 Markdown）
内置多会话工作台与独立 **Quick Chat 全局快速提问浮窗**（默认 `Ctrl+Alt+Space`），支持思考过程折叠、低/中/高推理深度切换、Google 联网搜索引用、跨工作区快速挂载与管理附件、会话全区域拖放与 `⌘V` 粘贴图片/文件、左侧提问圆点导航（含较早对话按天折叠胶囊与纯文本悬停预览）、智能「猜你想问」续问建议，以及离线 KaTeX 数学公式、Mermaid 现代主题图表（支持独立放大查看窗口）、语法高亮、Callout 提示框、脚注与 YouTube/B站浮窗播放。

<p align="center">
  <img src="docs/screenshots/ai-light.jpg" width="49%" alt="AI 助手 - GitHub 浅色" />
  <img src="docs/screenshots/ai-dark.jpg" width="49%" alt="AI 助手 - IDEA 深色" />
</p>

### 4. 四大设置中心（外观 / 会话 / 系统热键 / AI 与模型）
支持 12~20px 界面字号实时调节、GitHub 浅色 / IDEA 深色 / 跟随系统 / 按时间段自动切换、全局热键录制与冲突检测、可调运行日志级别，以及 Gemini API Key 本地 AES-GCM 加密存储（零钥匙串弹窗，支持从旧钥匙串一键导入）、自定义 Base URL 与 AI 专用 HTTP/SOCKS5 代理。

<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="49%" alt="设置 - 外观与主题" />
  <img src="docs/screenshots/settings-session.jpg" width="49%" alt="设置 - 会话与恢复" />
</p>
<p align="center">
  <img src="docs/screenshots/settings-system.jpg" width="49%" alt="设置 - 系统与热键" />
  <img src="docs/screenshots/settings-ai.png" width="49%" alt="设置 - AI 与模型" />
</p>

---

## 核心特性

### 1. 工作区管理与 Finder 风格列表
- **Finder 原生 `.inset` 列表**：图标与文件名合并为「名称」列，搭配交替斑马纹、统一冷灰蓝选中态（`#DCE8FB` + 1px 细边框）及截断触发式悬浮提示。
- **置顶与组内拖拽排序**：置顶工作区固定顶部并对齐图钉图标，支持组内拖拽调序与持久化保存。
- **双场景右键菜单**：工作区条目右键（启动、置顶、重命名、导出、删除）与空白区右键（新建、导入、按修改时间排序、打开数据目录）职责分离，采用单色 SF Symbol。
- **安全文件操作**：支持单色文件备注（拼音检索 + 批量编辑）、`重命名磁盘原文件...`（自动同步更新所有引用该文件的工作区与备注）、跨区拖拽移动（按住 `⌥` 切换为复制）、重复文件高亮定位、`⌫` 移除与 `⌘Z` 撤销，以及逐级父目录回退断链修复。

### 2. 最近历史与高效归档
- **Spotlight 近期文档**：定时刷新近期访问文档与静默快照备份（`AutoSave.txt`）。
- **无痛归档流**：拖动历史文件时左侧工作区栏自动弹出并在松手后收回；支持 `⌘S`（及右键 `复制到工作区 ▶ 新建工作区并保存...`）按过滤词、单文件或公共目录自动生成语义化工作区名称。
- **分类限流恢复**：按 Word → Excel → PPT → PDF 分类限流一键恢复最近会话（`⇧⌘R`）。

### 3. 原生 AI 助手与富媒体 Markdown
- **多会话与 Quick Chat**：主窗口 AI 工作台支持会话搜索、置顶、归档、重命名、`↑ / ↓`（输入框内可用 `⌥⌘↑/↓`，展开归档后可穿透切换）及按住 `⌘` 浮现 `⌘1~⌘9` 快速切换；全局热键 `Ctrl+Alt+Space` 随时呼出独立 Quick Chat 浮窗。
- **长会话快速导航**：消息区左侧内置提问圆点轨道，支持滚轮同步高亮、悬停纯文本摘要卡片、点击直达对应轮次，超过 10 轮时自动将较早对话按天折叠为胶囊分组；右下角提供智能自动隐藏的「回到顶部 / 回到底部」快捷按钮。
- **工作区上下文与多模态**：支持拖放文件/图片到会话任意位置（含文本输入区）或 `⌘V` 粘贴；`+ 工作区文件` 弹窗支持多工作区胶囊切换（`全部工作区` / `更多`）、`已附加(N)` 筛选管理与一键清空附件，离线提取 PDF、Office、代码文本并支持 Quick Look 预览。
- **富媒体渲染与极速切换**：离线 KaTeX 数学公式、Mermaid 现代配色流程图（支持「放大查看」独立缩放窗口）、GitHub 语法高亮、GFM 任务列表/删除线、Callout 提示框、`<details>` 折叠块、交互式脚注、表格列宽自适应、YouTube / B站预览卡片与内嵌浮窗播放，以及智能「猜你想问」；内置 WebKit 预热与 Mermaid SVG / KaTeX 高度 / Markdown 富文本缓存，长混合会话切换流畅顺滑。

### 4. Everything 风格检索与全键盘流
- **即时打字过滤**：在文件列表直接打字即可触发过滤，支持中文全拼与首字母。
- **组合语法**：空格（与）、`|`（或）、`!`（排除）、`ext:pdf,docx`（按扩展名筛选）、`path:目录` 或 `/`（按完整路径筛选）、`all:关键词`（跨全部工作区检索，当前区 0 命中时亦会自动兜底提示，支持右键定位到所属工作区）。
- **Antigravity 风格快捷提示**：按住 `⌘` 超过 180ms 自动浮现 `⌘1~⌘9`（切换第 1~9 个工作区 / AI 会话）与 `⌘N`（新建）角标提示。
- **Quick Look 与双主题**：选中文件按 `Space` 呼出 macOS 原生 Quick Look 预览；内置 **GitHub 浅色** 与 **JetBrains IDEA 深色** 主题，支持跟随系统与定时切换。

---

## 快捷键速查（macOS 惯例）

| 分类 | 快捷键 | 说明 |
| :--- | :--- | :--- |
| **全局与窗口** | `Ctrl+Cmd+W` | 全局唤醒 / 隐藏主窗口（可在设置中自定义） |
| | `Ctrl+Alt+Space` | 全局呼出 Quick Chat 快速提问浮窗（可在设置中自定义） |
| | `Esc` | 关闭预览/行内重命名/Quick Chat、清空过滤或隐藏主窗口 |
| | `⌘,` / `⌘?` / `⌘Q` | 打开设置 / 查看帮助 / 完全退出 |
| **导航与检索** | `⌃Tab` / `⇧⌘1~3` | 切换「工作区管理 / 最近历史 / AI 助手」 |
| | `⌘1 ~ ⌘9` | 快速切换第 1~9 个工作区或 AI 会话（按住 `⌘` 显示角标） |
| | `⌘N` / `↑ ↓` | 新建工作区或对话 / 上下切换（AI 输入框可用 `⌥⌘↑/↓`） |
| | `⌘F` / `⌘L` / `⌘B` / `⌘R` | 聚焦搜索框 / 聚焦文件列表 / 折叠侧边栏 / 刷新 |
| **文件与工作区** | `↩` / `⌘↩` / `Space` | 打开文件或启动工作区 / 在访达中定位 / Quick Look 预览 |
| | `⌥↩` | 重命名当前工作区 / 单选磁盘原文件 |
| | `⌥↑ / ⌥↓` | 上移 / 下移选中文件顺序 |
| | `⌫` / `⌘Z` | 从工作区移除（不删原文件）/ 撤销移除或调序 |
| | `⌘S` / `⇧⌘R` | 保存或另存为新工作区 / 按分类限流恢复最近会话 |
| | `⌘C` / `⇧⌘C` / `⌘V` | 复制文件对象 / 复制文件路径 / 粘贴路径或图片文件 |
| **AI 对话** | `↩` / `⇧↩` / `⌥↩` | 发送消息 / 换行 |
| | `⌘+点击胶囊` | 直接发送「猜你想问」建议（普通点击填入/替换） |

---

## 本地构建与测试

需要 macOS 13+ 与 Xcode Command Line Tools（Swift 5.9+）：

```bash
# 运行 5 大模块化自动化测试套件
swift run --build-system native WorkspaceManagerCoreTestRunner

# 构建 Universal Binary (.app + .dmg)
bash scripts/build_universal.sh
```

构建产物位于 `dist/` 目录：
- `dist/工作区管理器 Pro.app`
- `dist/WorkspaceManagerPro-v1.1.0-macOS-universal.dmg`

---

## 自动发布 (GitHub Actions)

仓库已配置 `.github/workflows/release.yml`：
- 推送到 `main` / `master` 或发起 PR 时自动运行单元测试与通用版构建校验；
- 推送版本标签（如 `git tag v1.1.0 && git push origin v1.1.0`）时，自动编译签名并创建 GitHub Release，附带上传 `WorkspaceManagerPro-v1.1.0-macOS-universal.dmg`。
