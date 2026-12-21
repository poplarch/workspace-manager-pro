# 工作区管理器 Pro (WorkspaceManagerMac)

基于 **SwiftUI + AppKit** 原生打造的 macOS 高效文件工作区管理与检索工具（支持 macOS 13.0+，`arm64` + `x86_64` Universal Binary），数据与配置完全兼容 PyQt5 版工作区结构，零破坏原文件。

---

## 界面预览与功能说明

### 1. 工作区管理（GitHub 浅色 / JetBrains IDEA 深色）
左侧支持置顶图钉、组内拖拽排序、`⌘1~⌘9` 快捷切换与双场景右键菜单；右侧采用 macOS Finder 原生 `.inset` 斑马纹列表，统一冷灰蓝选中态，支持文件备注、磁盘原文件重命名与 `Space` 原生 Quick Look 预览。

<p align="center">
  <img src="docs/screenshots/workspace-light.png" width="49%" alt="工作区管理 - GitHub 浅色" />
  <img src="docs/screenshots/workspace-dark.png" width="49%" alt="工作区管理 - IDEA 深色" />
</p>

### 2. 最近历史与快速归档
自动聚合 Spotlight 近期文档并定时静默快照备份；支持 Everything 风格即时过滤、拖放文件自动弹出工作区栏、右键或 `⌘S` 语义化智能命名保存为新工作区，以及 Word → Excel → PPT → PDF 分类限流恢复（`⇧⌘R`）。

<p align="center">
  <img src="docs/screenshots/history-light.jpg" width="49%" alt="最近历史 - GitHub 浅色" />
  <img src="docs/screenshots/history-dark.jpg" width="49%" alt="最近历史 - IDEA 深色" />
</p>

### 3. 外观设置与双主题切换
支持 12~20px 界面字号实时调节、GitHub 浅色 / IDEA 深色 / 跟随系统 / 按时间段自动切换，以及全局唤醒热键（默认 `Ctrl+Cmd+W`）与可调日志级别。

<p align="center">
  <img src="docs/screenshots/settings-light.png" width="49%" alt="设置 - GitHub 浅色" />
  <img src="docs/screenshots/settings-dark.png" width="49%" alt="设置 - IDEA 深色" />
</p>

### 4. 全键盘快捷键与使用说明
内置完整 macOS 惯例快捷键速查面板（`⌘?` 随时呼出），配合按住 `⌘` 浮现的工作区快捷角标，实现全键盘高效操作。

<p align="center">
  <img src="docs/screenshots/help-light.jpg" width="49%" alt="快捷键与使用说明 - GitHub 浅色" />
  <img src="docs/screenshots/help-dark.jpg" width="49%" alt="快捷键与使用说明 - IDEA 深色" />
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

### 3. Everything 风格检索与全键盘流
- **即时打字过滤**：在文件列表直接打字即可触发过滤，支持中文全拼与首字母。
- **组合语法**：空格（与）、`|`（或）、`!`（排除）、`ext:pdf,docx`（按扩展名筛选）、`path:目录` 或 `/`（按完整路径筛选）、`all:关键词`（跨全部工作区检索，当前区 0 命中时亦会自动兜底提示，支持右键定位到所属工作区）。
- **Antigravity 风格快捷提示**：按住 `⌘` 超过 180ms 自动浮现 `⌘1~⌘9`（切换第 1~9 个工作区）与 `⌘N`（新建工作区）角标提示。
- **Quick Look 与双主题**：选中文件按 `Space` 呼出 macOS 原生 Quick Look 预览；内置 **GitHub 浅色** 与 **JetBrains IDEA 深色** 主题，支持跟随系统与定时切换。

---

## 快捷键速查（macOS 惯例）

| 分类 | 快捷键 | 说明 |
| :--- | :--- | :--- |
| **全局与窗口** | `Ctrl+Cmd+W` | 全局唤醒 / 隐藏主窗口（可在设置中自定义） |
| | `Esc` | 关闭预览/行内重命名、清空过滤或隐藏主窗口 |
| | `⌘,` / `⌘?` / `⌘Q` | 打开设置 / 查看帮助 / 完全退出 |
| **导航与检索** | `⌃Tab` / `⇧⌘1` / `⇧⌘2` | 切换「工作区管理 / 最近历史」 |
| | `⌘1 ~ ⌘9` | 快速切换第 1~9 个工作区（按住 `⌘` 显示提示） |
| | `⌘N` / `↑ ↓` | 新建工作区 / 在工作区列表中上下切换 |
| | `⌘F` / `⌘L` / `⌘B` / `⌘R` | 聚焦搜索框 / 聚焦文件列表（自动选首行）/ 折叠侧边栏 / 刷新 |
| **文件与工作区** | `↩` / `⌘↩` / `Space` | 打开文件或启动工作区 / 在访达中定位 / Quick Look 预览 |
| | `⌥↩` | 重命名当前工作区 / 单选磁盘原文件 |
| | `⌥↑ / ⌥↓` | 上移 / 下移选中文件顺序 |
| | `⌫` / `⌘Z` | 从工作区移除（不删原文件）/ 撤销移除或调序 |
| | `⌘S` / `⇧⌘R` | 保存或另存为新工作区 / 按分类限流恢复最近会话 |
| | `⌘C` / `⇧⌘C` / `⌘V` | 复制文件对象 / 复制文件路径 / 粘贴路径或文件到工作区 |

---

## 本地构建与测试

需要 macOS 13+ 与 Xcode Command Line Tools（Swift 5.9+）：

```bash
# 运行核心单元测试
swift run --build-system native WorkspaceManagerCoreTestRunner

# 构建 Universal Binary (.app + .dmg)
bash scripts/build_universal.sh
```

构建产物位于 `dist/` 目录：
- `dist/工作区管理器 Pro.app`
- `dist/WorkspaceManagerPro-v1.0.0-macOS-universal.dmg`

---

## 自动发布 (GitHub Actions)

仓库已配置 `.github/workflows/release.yml`：
- 推送到 `main` / `master` 或发起 PR 时自动运行单元测试与通用版构建校验；
- 推送版本标签（如 `git tag v1.0.0 && git push origin v1.0.0`）时，自动编译签名并创建 GitHub Release，附带上传 `WorkspaceManagerPro-v1.0.0-macOS-universal.dmg`。
