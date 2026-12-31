import Foundation

public let APP_VERSION = "1.3.6"

public struct ChangelogEntry: Identifiable, Equatable {
    public let id: String
    public let version: String
    public let date: String
    public let items: [String]

    public init(version: String, date: String, items: [String]) {
        self.id = version
        self.version = version
        self.date = date
        self.items = items
    }
}

public let CHANGELOG_ENTRIES: [ChangelogEntry] = [
    ChangelogEntry(
        version: "1.3.6",
        date: "2026-12-31",
        items: [
            "新增用户反馈渠道（GitHub Issue + 邮件兜底）：在「设置 → 通用 → 反馈问题…」、帮助弹窗页脚与菜单栏「帮助 → 反馈问题…」统一接入反馈弹窗，支持切换 `Bug 反馈` / `功能建议`、一键预填并打开 GitHub Issue，同时提供 `mailto:poplarch@gmail.com` 邮件兜底。",
            "脱敏诊断信息与超长截断保护：默认附带并可预览脱敏环境摘要（版本、macOS 版本、架构、AI 通道、主题与日志级别），自动过滤本地路径、URL、Key/Token 与代理凭据；URL 超长时二分截断正文并保留诊断尾部，不传 `template=` 确保 GitHub 稳定预填。",
            "补齐仓库 Issue 表单模板与测试套件：新增 `.github/ISSUE_TEMPLATE/`（`bug_report.yml`、`feature_request.yml`、`config.yml`）与第 16 组测试套件 `FeedbackHelperTests`，全部 16 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.5",
        date: "2026-12-31",
        items: [
            "Markdown 列表续行解析与悬挂对齐修复：支持 CommonMark 缩进续行（有序、无序、任务列表及松散续段），自动归并至对应列表项并去除行首多余半角空格；续行正文使用 `firstLineHeadIndent = headIndent` 与列表标题首字严格左对齐，保留 3pt 微间距（松散续段 6pt），导出 HTML/PDF 同步消除多余前导空格。",
            "侧边栏悬停预览卡片稳定性修复：将 `didResignKey` / `willClose` 通知过滤至当前宿主窗口 `windowNumber`，避免离屏渲染窗口（Mermaid / PDF 导出）或弹窗误关悬停卡片；在 `NSTrackingArea` 补充 `.mouseMoved` 监听与恢复机制，滚动、点击或键盘切换后轻移鼠标即可即时重现。",
            "TDD 测试覆盖扩展：新增 `list_item_continuation_parsing`、`prose_list_continuation_hanging_indent` 并扩充 `regression_hover_preview_policy`，全部 15 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.4",
        date: "2026-12-31",
        items: [
            "会话完整导出为 Markdown 与分页 A4 PDF（不含思考过程）：侧栏右键与聊天区 `…` 菜单新增「导出为 Markdown…」与「导出为 PDF…」，空会话自动隐藏；默认不泄露本地附件绝对路径。",
            "Markdown 跨平台目录与纯净大纲树：顶部生成可点击 `## 目录` 与显式锚点 `<a id=\"qN\"></a>`（适配 GitHub / Typora / Obsidian / VS Code / Notion），每个提问作为 `## 提问 N` 标题；代码块感知将 AI 回复小标题对齐到 `###` 起，不改写代码注释，「助手」与「参考来源」不污染大纲树。",
            "A4 分页矢量 PDF + 中文自动书签：通过独立离屏 `WKWebView` 与静默 `NSPrintOperation` 输出标准 A4 多页矢量 PDF（每页对称留白、表头跨页重复、强制亮色印刷风）；通过 ISO 32000-1 增量更新无损写入 UTF-16BE 中文 `/Outlines` 书签，打开「预览」侧栏目录即可按提问一键跳转。",
            "PDF 图表混排与配色优化：连续 `xychart-beta` 自动排成双列并排网格、限高防巨幅留白、标题与图表绑定（`.wmp-keep-together`）杜绝孤立标题；配置高对比印刷色板 `plotColorPalette` 并解码 Mermaid v11 图例 `&lt;` / `&gt;` 双重转义。",
            "稳定性修复：修复流式结束时 Mermaid `onChange(of: isStreaming)` 读取旧 `self.isStreaming` 导致卡在「正在渲染图表…」的问题；为 `SessionPDFRenderer` 与 `DiagramRenderWorker` 离屏 `NSWindow` 设置 `isReleasedWhenClosed = false`，彻底根除关闭窗口触发的 `objc_release` 双重释放崩溃。",
            "TDD 测试套件扩展：新增第 15 组测试套件 `SessionExportTests`（文件名清理、XSS/URL 防护、Markdown 目录与大纲对齐、中文 PDF 书签回读校验、崩溃防护与源码门禁），全部 15 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.3",
        date: "2026-12-31",
        items: [
            "Mermaid 图表渲染稳定性修复：流式输出期间暂缓渲染并显示「正在生成图表…」，流式结束自动触发最终渲染；清理失败渲染残留的 `#d<id>` 错误节点，增加 `takeSnapshot` 瞬态重试与 `WebContent` 崩毁/失败自动重建，失败时右上角提供「重试」按钮。",
            "ACP 无应答与卡死修复：新增按 `config.timeoutSeconds` 计时的空闲超时看门狗（含 `stderr` 诊断摘要）与 `cancel` 1.5s 兜底释放；透出 `tool_call` 与权限拦截实时状态（不污染正文）；新建 ACP 会话自动附加纯对话能力边界说明，引导图表直接输出 `mermaid` 代码块。",
            "Markdown 宽表格自适应与 `1:1 原宽` 切换：5 列及以上表格默认按页面宽度自适应排布且不裁切右侧列，紧凑内边距收至 `10pt`；被显著压缩时右上角提供「`1:1 原宽` / 适应宽度」一键切换。",
            "设置页初始焦点与 `Esc` 修复：初次打开设置窗口不再自动聚焦字号输入框，移除数字步进器上的 `Esc` 清空逻辑，按 `Esc` 不再误清字号。",
            "TDD 测试与门禁扩展：新增 `diagram_streaming_render_policy`、`acp_tool_status_and_timeout_policy`、宽表格 `planTableDisplay` 断言及源码级守卫，全部 14 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.2",
        date: "2026-12-31",
        items: [
            "设置界面全面重构（Glosslet 风格顶部图标 Tab + 6 个一屏免滚动页）：拆分为「通用 / 工作区 / 热键 / 模型 / 账号与密钥 / 网络与提示」，释放侧栏宽度并保持统一 `#FAFAFB` / `bgCard` 视觉体系。",
            "新增「模型」全宽一览表格：集中展示可用模型、来源（订阅 / API）、动态思考档位、服务商、模型 ID 与默认标记，支持服务商筛选、单击选中、双击设为默认与一键「同步模型」。",
            "代理严格校验与明确通道提示：新增 `SettingsLayoutPolicy.parseProxyURL`（非法格式测试前直接报错，杜绝静默回退直连/TUN），测试成功明确区分「代理可用 (host:port)」与「系统网络可用」。",
            "TDD 自动化测试扩展：新增第 14 组测试套件 `SettingsLayoutTests`（9 组断言覆盖 6 页契约、模型聚合去重、思考档位摘要、代理校验与通道文案），为 `AIProvider` 补充 `Sendable`，全部 14 组测试套件与发布门禁通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.1",
        date: "2026-12-31",
        items: [
            "冷启动图表会话自动滚动修复：将底部锚点由固定 0.75s 改为滑动空闲窗口（空闲 1.8s / 上限 6.0s），确保冷启动 Mermaid / KaTeX 渲染完成后仍稳稳停在最底部；用户任意滚动即立即解除。",
            "更新日志支持折叠浏览：默认展开最新 2 个版本，历史版本折叠为单行摘要（显示更新条数与日期），支持「全部展开 / 仅看最新」、超 12 个版本时渐进式「展开更早的版本」与 `Esc` 关闭。",
            "自动化测试扩展：新增 `scroll_sliding_bottom_anchor_grace` 与 `ux_changelog_collapse_policy`，全部 13 组测试套件与发布门禁通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.3.0",
        date: "2026-12-30",
        items: [
            "弹窗系统全面重构：新增统一 `AppAlertPresenter`（语义色圆角徽标、实心红色危险按钮、可选明细卡片、`Esc/Return` 快捷键），彻底清除全部 18 处系统 `NSAlert`；并升级编辑备注、存为新工作区、重命名工作区/原文件及「最近删除」弹窗。",
            "修复嵌套弹窗延迟与隐藏：`AlertHostPolicy` 自动追踪最顶层活跃 sheet，短弹窗（如单条「最近删除」或折叠态 Quick Chat）以置顶居中浮窗即时弹出，绝不排队阻塞在父窗口背后。",
            "Antigravity 风格侧栏悬浮卡片：AI 会话与工作区侧栏均升级为右侧悬浮详情卡（冷启动 280ms、相邻滑行 40ms），内置弹出前坐标复检、100ms 轻量巡检与 `pendingId/activeId` 防竞态，杜绝失焦残留与滑行漏弹；全局 tooltip 延迟从 ~1200ms 提速至 350ms。",
            "文件列表体验升级：支持双击任意表头分隔线像素级自适应列宽并放宽「最近活动 / 大小」上限；修复选中行悬停快捷操作图标白底白字不可见与横向切换按钮条消失，并将胶囊始终锚定在可视区右边缘内；「仅快捷方式 · N 个文件」改为与工作区标题同行基线对齐。",
            "菜单、设置与帮助全面精简：统一全部右键菜单与顶部菜单栏文案及右侧真实快捷键，按首次使用视角重写设置项说明、帮助弹窗与全应用 hover/tooltip。",
            "窗口生命周期与设置增强：修复首次启动及输入钥匙串密码后主窗口未显示问题，统一 `WindowGeometryPolicy` 窗口尺寸与位置持久化并支持双击顶栏最大化/还原；新增专用代理连通性测试（`https://www.google.com`）、只读环境变量代理提示及 ACP 未登录拉起终端登录。",
            "发布级自动化回归门禁：在 `RegressionCoverageTests` 新增 `regression_alert_host_policy_and_nested_sheets`、`regression_hover_preview_policy`、`regression_table_column_autofit_policy` 及 `regression_ui_hygiene_and_contrast_gate`（含 WCAG 对比度、零 `NSAlert`、零 `@State`、菜单省略号规范与文档版本同步校验），全部 13 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.10",
        date: "2026-12-30",
        items: [
            "中文阅读排版全面升级：引入 TextKit 1 原生可选中跨块排版引擎（`MarkdownProseLayoutEngine` + `SelectableMarkdownProseView`），优化中英混排字距/行高、禁用中文伪斜体、标题上大下小节奏、740pt 舒适阅读宽、圆角紧贴行内代码胶囊与无边框左竖条 Callout。",
            "表格防裁切与装饰精准绘制：4 列以内表格按可用宽度等比收敛不截断，连续引用竖条、分割线、H1 下划线与代码胶囊全部基于精确字形矩形绘制，彻底解决跨块拖选失效与排版重叠问题。",
            "Mermaid 与 LaTeX 单常驻渲染器：新增离屏共享 `DiagramRenderWorker`（JS/CSS 进程内仅编译一次），将 Mermaid 流程图与 KaTeX 公式渲染为精准 2x Retina 图像并支持缓存秒开；修复 negative/偏移 `viewBox` 白边与 Retina 屏误拍 4x 大图导致的内存暴涨。",
            "图表自适应布局重构：基于确定性尺寸算法锁定精确宽高（杜绝 SwiftUI 挤压与大片白边），完整适应卡片且永不放大；缩放低于 85% 时自动提供「1:1 原图 / 适应卡片」双向滚动切换，点击仍支持无损矢量大图预览。",
            "会话滚动位置策略：重构为进程级内存记忆 + 同步挂载恢复，重启 App 后初次进入已有会话自动定位到底部，运行期间切换会话及标签页均精确记忆各自滚动位置。",
            "自动化测试扩展：新增 `ProseLayoutTests`、`DiagramLayoutTests`（220 组穷举不变量）与 `SessionScrollPolicyTests`，全部 10 组测试套件通过。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.9",
        date: "2026-12-30",
        items: [
            "接入官方 ACP 无头协议（默认优先使用本机 `agy acp` 复用 Google AI Pro 订阅额度，单常驻进程复用、15 分钟空闲回收、崩溃自愈，绝不读取认证凭据，权限请求默认拒绝）；额度上限时弹窗提示，仅在已配置备用 API Key 时提供单次重试。",
            "ACP 模型列表与思考深度动态同步：与 API Key 列表彻底隔离，自动同步各模型支持的思考档位（如 Neon / Helium / Hydrogen 支持「低 / 中 / 高 / 极高」，Carbon / Claude 支持「低 / 中 / 高」，Orchestrator 自动隐藏）。",
            "Quick Chat 隐藏与停止解耦：按 Esc 或失焦隐藏浮窗时继续在后台生成，仅点「停止」或「清空」才会中止，退出应用时自动清理。",
            "设置页修复：修复「专用代理」与「API Base URL」占位符被 SwiftUI 自动识别为蓝色链接的问题。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.8",
        date: "2026-12-29",
        items: [
            "设置面板全面重构：采用 macOS 原生分组卡片、Switch 开关、SF Symbol 图标徽章、统一 26pt 控件高度与分段提供商切换，修复快捷键录制截断问题并精简说明文案。",
            "主界面与 Quick Chat 体验打磨：统一工作区管理、最近历史与 AI 助手的按钮高度和 SF Symbol 图标标签，全面精简搜索框占位符、空状态指引及状态栏文案。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.7",
        date: "2026-12-29",
        items: [
            "最近历史分类切换性能优化：将多次重叠 Spotlight 扫描合并为单次扫描分桶并缓存各分类结果，点击「文档 / 媒体 / 代码 / 全部」胶囊可即时切换无等待，整体刷新耗时显著降低。",
            "同步优化备注编辑时的分类缓存更新及胶囊整块点击热区。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.6",
        date: "2026-12-29",
        items: [
            "最近历史智能补齐与最近活动排序：不足扫描上限时自动按 -30/-14 → -90 → -180 → -365 天阶梯放宽窗口，并按最近活动时间（max(最后打开时间, 修改时间)）降序排列；时间列标题同步调整为「最近活动」，单个工作区仍保留「修改时间」。",
            "最近历史顶栏新增分类切换胶囊（文档 / 媒体 / 代码 / 全部）：默认选中「文档」并记忆上次选择，先按类型过滤再计入扫描上限，避免项目源码与配置文件挤占文档展示名额。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.5",
        date: "2026-12-29",
        items: [
            "新增 GitHub Releases 自动检查更新：支持定时或手动检查新版本、展示更新日志，并在应用内一键下载覆盖安装当前位置。",
            "新增 AI 会话 7 天回收站（「最近删除」）：删除会话直接进入最近删除列表，支持 ⌘Z 立即恢复或 7 天内随时还原，彻底删除与清空全部需二次确认（清空后自动切回主界面）。",
            "新增 AI 会话全局搜索（⌘K / 侧边栏 🔍）：支持按标题、正文与附件检索全部活动与已归档会话，支持方向键 ↑/↓ 与鼠标悬停切换焦点、Enter 直达首处匹配消息、Esc 隐藏浮层。",
            "新增单会话正文查找（⌘F / 顶部 🔍）：显示 1/N 匹配计数与上下跳转，其余匹配项柔和黄底高亮、当前焦点项橙色高对比高亮并平滑滚动到可视区中上方（不遮挡），Esc 关闭。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.4",
        date: "2026-12-28",
        items: [
            "优化 AI 助手 Markdown 行内代码选区高亮：将行内代码底色改为半透明，拖选复制时系统蓝色高亮可自然透出，不再被纯色背景遮挡。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.3",
        date: "2026-12-28",
        items: [
            "修复 Quick Chat 与长会话中滚动到 Mermaid 流程图或 KaTeX 公式位置时仍显示空白的问题（在窗口挂载与布局阶段补齐滚动容器 bounds 监听，确保进入可见区域后立即渲染）。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.2",
        date: "2026-12-28",
        items: [
            "修复 AI 助手发出消息后界面未即时刷新、需等待生成结束后才显示问题和回复的 BUG（恢复编译器自动合成 objectWillChange 与全部 @Published 通知链路）。",
            "支持按会话隔离流式任务与输入草稿：生成期间可自由切换其他会话，未发送草稿按会话自动保留并在切回时恢复。",
            "优化新会话首次发送消息与空会话切换时的滚动定位，确保问题与回复立即置顶可见。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.1",
        date: "2026-12-25",
        items: [
            "已归档会话点一下展开，再点一下收起。搜索到已归档会话时仍会自动展开。",
            "按住上下方向键切换会话时，侧栏高亮跟着走，停住后再绘制最后一条对话。单独按一下或用鼠标点击仍然马上打开。",
            "公式和 Mermaid 图进入可见区域后再加载。修复因此导致的会话内 Mermaid 图表空白。",
            "删除已有消息的会话前会确认，默认按钮是取消。没有消息的空会话仍直接删除。"
        ]
    ),
    ChangelogEntry(
        version: "1.2.0",
        date: "2026-12-25",
        items: [
            "AI 助手同时支持 Gemini 与 Grok。可登录 xAI 账号或填写 API Key，在对话栏切换供应商、模型和思考深度；Grok 显示思考摘要，联网搜索和图片、PDF 附件会随当前供应商发送。",
            "已有对话跨供应商切换时，可选择附上摘要再交接，或直接切换。同一供应商切换不会摘要。",
            "回答和参考来源中的网页在主窗口右侧打开，默认手机版，可切到桌面版，也可在系统浏览器打开。打开预览时对话区让出宽度，Esc 先关闭预览。",
            "右键「移到废纸篓」会从所有工作区列表移除该文件；⌘Z 从废纸篓移回并恢复列表与备注。取消确认不会删除文件。⌫ 仍只移除列表记录。",
            "切换历史会话只刷新一次界面，未变化的消息不再重复解析 Markdown。"
        ]
    ),
    ChangelogEntry(
        version: "1.1.2",
        date: "2026-12-23",
        items: [
            "优化 AI 助手主窗口默认居中阅读宽度，由 700pt 提升至 860pt（实际内容区 820pt），大幅改善代码块、表格与 Mermaid 流程图的横向展示空间与阅读观感。",
            "修复状态栏托盘菜单「更多选项 → 开机自启动」在勾选状态下的图标列空白间距问题，保持菜单项图标与文字左边缘像素级对齐。"
        ]
    ),
    ChangelogEntry(
        version: "1.1.1",
        date: "2026-12-23",
        items: [
            "修复 Quick Chat 流式输出 Mermaid 图表时因早期分片渲染失败而回退显示源码的问题（保持 WebView 常驻挂载、为初始化接入防抖并隔离过期渲染回调）。",
            "为 Quick Chat 浮窗补齐与主窗口一致的右下角自动隐藏「回到顶部 / 回到底部」双跳转按钮，支持滚动显现、静止自动淡出与悬停提示。",
            "修复在 Quick Chat 中打开 Mermaid 放大预览或视频浮窗时触发主浮窗失焦收起的问题，并支持直接拖拽文件到 Quick Chat 面板作为附件。",
            "补充中英双语 README 文档（README.md / README.en.md）与语言快速切换。"
        ]
    ),
    ChangelogEntry(
        version: "1.1.0",
        date: "2026-12-23",
        items: [
            "原生 AI 助手（Google Gemini）：内置多会话工作台与独立 Quick Chat 全局浮窗（默认 Ctrl+Alt+Space），支持思考过程展示与低/中/高推理深度切换、Google 联网搜索引用来源、API Key 钥匙串安全存储、自定义 Base URL 与 HTTP/SOCKS5 专用代理。",
            "多模态工作区上下文分析：支持一键挂载当前工作区全部文件、拖拽或 ⌘V 直接粘贴剪贴板图片与文件、离线解析 PDF/Office/代码/纯文本并支持附件缩略图与 Quick Look 预览。",
            "完整富媒体 Markdown 渲染：支持离线 KaTeX 数学公式（块级/行内）、Mermaid 流程图与时序图（含流式渲染防抖）、GitHub 风格代码语法高亮、GFM 任务列表与删除线、Callout 提示框、折叠详情块与交互式脚注、表格列宽自适应、YouTube / Bilibili 视频预览卡片与内嵌浮窗播放。",
            "智能续问与高效会话流：支持自动生成「猜你想问」建议（点击替换/追加与持久化）、会话归档/置顶/重命名/搜索、↑/↓ 切换会话、按住 ⌘ 显示 1~9 快捷切换角标，以及复制 Markdown / 富文本。",
            "工程质量与测试保障：拆分为 5 大模块化自动化测试套件（核心工具、工作区仓库、AI 存储、Markdown 富媒体与 AppKit 冒烟测试），并优化流式 Markdown 解析与代码高亮缓存性能。"
        ]
    ),
    ChangelogEntry(
        version: "1.0.0",
        date: "2026-12-16",
        items: [
            "MacOS 原生版本：基于 SwiftUI + AppKit 1:1 复刻，原生支持 Apple Silicon (arm64) 与 Intel (x86_64) 通用二进制，完全兼容 PyQt5 版工作区数据与配置。",
            "双主题与统一视觉：内置 GitHub 浅色与 JetBrains IDEA 深色主题（支持跟随系统与定时切换），全界面统一冷灰蓝选中高亮与 1px 细边框，文件列表采用 macOS Finder 原生 .inset 斑马纹及图标+名称合并列，悬浮仅在截断/备注/缺失时精简提示。",
            "工作区管理：左对齐下划线顶栏、工作区条目/空白区双场景右键菜单（单色 SF Symbol 对齐）、置顶图钉与组内拖拽排序、导入导出、逐级父目录回退断链修复、重命名磁盘原文件（同步更新所有工作区与备注）、跨区移动/按住 ⌥ 复制、重复文件高亮定位、Delete 移除后 Cmd+Z 撤销、单色文件备注、删除按置顶/普通分组回选及安全移入废纸篓。",
            "最近历史与高效归档：定时自动刷新 Spotlight 近期文档与静默快照备份、拖动文件自动弹出工作区栏并在松手后收回、右键「复制到工作区 ▶ 新建工作区并保存」、Cmd+S 上下文语义化智能命名（支持过滤词/单文件/公共目录）、Word→Excel→PPT→PDF 分类限流恢复。",
            "Everything 风格检索与全键盘流：支持列表直接打字过滤、全拼/首字母、空格(与)/|(或)/!(排除)、ext: 按扩展名精准筛选（如 ext:pdf、ext:doc,wps）、path: 查路径，以及 all: 跨全工作区检索（含 0 命中兜底提示与右键定位所属工作区）。",
            "全键盘与原生体验：全局热键（默认 Ctrl+Cmd+W）与冲突探测、按住 ⌘ 显示工作区 ⌘1~⌘9 与 ⌘N 快捷提示、⌥↩ 重命名、⌘R 刷新、⌘? 帮助、选中文件按 Space 呼出 MacOS 原生 Quick Look 面板、记忆窗口与侧边栏尺寸、动态标题与 Dock 点击重开、居中双栏设置及可调运行日志级别（默认 Silent）。"
        ]
    )
]

public enum FileTypeGroup: String {
    case doc = "DOC"
    case xls = "XLS"
    case ppt = "PPT"
    case pdf = "PDF"
    case img = "IMG"
    case code = "CODE"
    case zip = "ZIP"
    case other = "OTHER"

    public static func from(extension ext: String) -> FileTypeGroup {
        let e = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        switch e {
        case "doc", "docx", "wps", "rtf", "pages": return .doc
        case "xls", "xlsx", "et", "csv", "numbers": return .xls
        case "ppt", "pptx", "dps", "key": return .ppt
        case "pdf": return .pdf
        case "png", "jpg", "jpeg", "gif", "bmp", "svg", "webp", "heic": return .img
        case "py", "js", "ts", "ahk", "c", "cpp", "h", "java", "go", "rs", "swift", "json", "xml", "md", "txt": return .code
        case "zip", "rar", "7z", "tar", "gz": return .zip
        default: return .other
        }
    }
}

public func formatFileSize(_ bytes: Int64) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024.0) }
    if bytes < 1024 * 1024 * 1024 { return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0)) }
    return String(format: "%.2f GB", Double(bytes) / (1024.0 * 1024.0 * 1024.0))
}

public func cleanImportedPath(_ line: String) -> String {
    var clean = line.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")).trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.count >= 2 {
        if (clean.first == "\"" && clean.last == "\"") || (clean.first == "'" && clean.last == "'") {
            clean = String(clean.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    if clean.lowercased().hasPrefix("file://") {
        if let url = URL(string: clean), !url.path.isEmpty {
            return url.path
        }
        let stripped = String(clean.dropFirst(7))
        return stripped.removingPercentEncoding ?? stripped
    }
    return clean
}

public struct FileEntry: Identifiable, Hashable {
    public var id: String { sourceWorkspace.isEmpty ? path : "\(sourceWorkspace)::\(path)" }
    public let path: String
    public let name: String
    public let sizeBytes: Int64
    public let sizeStr: String
    public let mtime: TimeInterval
    public let timeStr: String
    public let sortKey: String
    public let exists: Bool
    public let isDirectory: Bool
    public var note: String
    public var sourceWorkspace: String = ""

    public let nameBlob: String
    public let pathBlob: String
    public var noteBlob: String

    public static func fromPath(
        _ rawPath: String,
        note: String = "",
        displayTimeOverride: TimeInterval? = nil
    ) -> FileEntry {
        let path = cleanImportedPath(rawPath)
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent.isEmpty ? path : url.lastPathComponent

        let fm = FileManager.default
        var isDirObj: ObjCBool = false
        let exists = fm.fileExists(atPath: path, isDirectory: &isDirObj)
        let isDir = exists && isDirObj.boolValue

        var sizeBytes: Int64 = 0
        var mtime: TimeInterval = 0
        var timeStr = "文件不存在"
        var sizeStr = "-"

        if exists {
            if let attrs = try? fm.attributesOfItem(atPath: path) {
                if !isDir, let sz = attrs[.size] as? NSNumber {
                    sizeBytes = sz.int64Value
                }
                if let modDate = attrs[.modificationDate] as? Date {
                    mtime = modDate.timeIntervalSince1970
                }
                if isDir {
                    // Shallow scan (direct children only, max 200) for folder activity time
                    if let children = try? fm.contentsOfDirectory(atPath: path) {
                        for child in children.prefix(200) {
                            let childPath = (path as NSString).appendingPathComponent(child)
                            if let cattrs = try? fm.attributesOfItem(atPath: childPath),
                               let cmod = cattrs[.modificationDate] as? Date {
                                let cm = cmod.timeIntervalSince1970
                                if cm > mtime { mtime = cm }
                            }
                        }
                    }
                    sizeStr = "<文件夹>"
                } else {
                    sizeStr = formatFileSize(sizeBytes)
                }
                if let override = displayTimeOverride {
                    mtime = override
                }
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
                timeStr = dateFormatter.string(from: Date(timeIntervalSince1970: mtime))
            } else {
                timeStr = "-"
                sizeStr = "-"
            }
        }

        let ext = url.pathExtension.lowercased()
        let group = FileTypeGroup.from(extension: ext).rawValue
        let sortKey = isDir ? "00_DIR_\(name)" : "\(group)_\(ext)_\(name)"

        let nameBlob = FileSearch.nameBlob(name: name)
        let pathBlob = FileSearch.pathBlob(path: path)

        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteBlob = FileSearch.noteBlob(cleanNote)

        return FileEntry(
            path: path,
            name: name,
            sizeBytes: sizeBytes,
            sizeStr: sizeStr,
            mtime: mtime,
            timeStr: timeStr,
            sortKey: sortKey,
            exists: exists,
            isDirectory: isDir,
            note: cleanNote,
            nameBlob: nameBlob,
            pathBlob: pathBlob,
            noteBlob: noteBlob
        )
    }

    public static func buildNoteBlob(_ raw: String) -> String {
        FileSearch.noteBlob(raw)
    }

    public mutating func updateNote(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = clean
        self.noteBlob = FileSearch.noteBlob(clean)
    }

    public func matchScore(query: String) -> Int {
        FileSearch.matchScore(
            query: query,
            name: name,
            isDirectory: isDirectory,
            sizeStr: sizeStr,
            nameBlob: nameBlob,
            pathBlob: pathBlob,
            noteBlob: noteBlob
        )
    }

    public func matches(query: String) -> Bool {
        matchScore(query: query) > 0
    }
}

public struct WorkspaceSummary: Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let mtime: TimeInterval
    public let isPinned: Bool
    public let fileCount: Int

    public init(name: String, mtime: TimeInterval, isPinned: Bool, fileCount: Int) {
        self.name = name
        self.mtime = mtime
        self.isPinned = isPinned
        self.fileCount = fileCount
    }
}

public enum LogLevel: String, CaseIterable, Identifiable {
    case silent
    case error
    case info
    case debug

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .silent: return "Silent（静默，不输出日志）"
        case .error: return "Error（仅错误）"
        case .info: return "Info（关键操作）"
        case .debug: return "Debug（详细调试）"
        }
    }
}

public enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case schedule
    case light
    case dark

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .schedule: return "按时间段切换深色"
        case .light: return "GitHub 浅色"
        case .dark: return "JetBrains IDEA 深色"
        }
    }
}

public struct AppConfig: Equatable {
    public var autoSaveInterval: Int = 1
    public var restoreWpsCount: Int = 3
    public var restoreEtCount: Int = 3
    public var restoreWppCount: Int = 3
    public var restorePdfCount: Int = 3
    public var maxScanFiles: Int = 40
    public var fontSize: Int = 14
    public var lastWorkspace: String = ""
    public var winW: Int = 1180
    public var winH: Int = 740
    public var winX: Int? = nil
    public var winY: Int? = nil
    public var sidebarWidth: Int = 250
    public var pinnedWorkspaces: [String] = []
    public var workspaceOrder: [String] = []
    public var globalHotkey: String = "Ctrl+Cmd+W"
    public var hideAfterLaunch: Bool = false
    public var minimizeOnClose: Bool = true
    public var themeMode: String = "system"
    public var darkStartHour: Int = 19
    public var darkEndHour: Int = 7
    public var logLevel: String = "silent"

    public init() {}
}

public enum HistoryWorkspaceNameSuggester {
    public static func suggest(
        filterText: String,
        targetPaths: [String],
        existingWorkspaceNames: Set<String>,
        now: Date = Date()
    ) -> String {
        let dfDay = DateFormatter()
        dfDay.dateFormat = "MMdd"
        let mmdd = dfDay.string(from: now)
        let dfTime = DateFormatter()
        dfTime.dateFormat = "HHmm"
        let hhmm = dfTime.string(from: now)

        func sanitize(_ raw: String) -> String {
            let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
            return raw.components(separatedBy: invalid).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func dedup(_ base: String) -> String {
            let clean = sanitize(base)
            guard !clean.isEmpty else { return "历史归档-\(mmdd)-\(hhmm)" }
            if !existingWorkspaceNames.contains(clean) {
                return clean
            }
            return "\(clean)-\(hhmm)"
        }

        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let tokens = q.split { $0 == " " || $0 == "|" }.map(String.init)
            for tok in tokens {
                if tok.hasPrefix("!") { continue }
                if tok.lowercased().hasPrefix("ext:") {
                    let ext = sanitize(String(tok.dropFirst(4)).split(separator: ",").first.map(String.init) ?? "")
                    if !ext.isEmpty {
                        return dedup("\(String(ext.prefix(10)))归档-\(mmdd)")
                    }
                } else {
                    let rawTok = tok.lowercased().hasPrefix("path:") ? String(tok.dropFirst(5)) : tok
                    let cleanTok = sanitize(rawTok)
                    if !cleanTok.isEmpty {
                        return dedup("\(String(cleanTok.prefix(12)))-\(mmdd)")
                    }
                }
            }
        }

        if targetPaths.count == 1, let only = targetPaths.first {
            let name = (only as NSString).lastPathComponent
            let stem = sanitize((name as NSString).deletingPathExtension)
            if !stem.isEmpty {
                return dedup(String(stem.prefix(18)))
            }
        }

        if !targetPaths.isEmpty {
            let genericFolders: Set<String> = ["downloads", "desktop", "documents", "下载", "桌面", "文稿", "users", ""]
            var folderCounts: [String: Int] = [:]
            for path in targetPaths {
                let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
                if !genericFolders.contains(parent.lowercased()) {
                    folderCounts[parent, default: 0] += 1
                }
            }
            if let top = folderCounts.max(by: { $0.value < $1.value }),
               top.value * 10 >= targetPaths.count * 7 {
                let cleanFolder = sanitize(top.key)
                if !cleanFolder.isEmpty {
                    return dedup("\(String(cleanFolder.prefix(14)))-\(mmdd)")
                }
            }

            if let first = targetPaths.first {
                let name = (first as NSString).lastPathComponent
                let stem = sanitize((name as NSString).deletingPathExtension)
                let shortStem = String(stem.prefix(8))
                if !shortStem.isEmpty {
                    return dedup("\(shortStem)等\(targetPaths.count)项-\(mmdd)")
                }
            }
        }

        return "历史归档-\(mmdd)-\(hhmm)"
    }
}
