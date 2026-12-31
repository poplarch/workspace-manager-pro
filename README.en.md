# WorkspaceManager Pro

<p>
  <a href="README.md">简体中文</a> | <strong>English</strong>
</p>

**Organize scattered files into workspaces, find anything in 1 second, and hand them straight to AI.**

A native macOS file workspace manager and **AI knowledge assistant** (macOS 13.0+, Universal Binary for Apple Silicon & Intel). It only tracks associations between files and workspaces — **never moving, modifying, or damaging your original files on disk**.

---

## Download & Install

- Download the latest **`.dmg` installer from [GitHub Releases](https://github.com/poplarch/workspace-manager-pro/releases/latest)**, open it, and drag the app into **Applications**.
- On first launch, if macOS shows an unidentified developer warning, go to **System Settings → Privacy & Security → Open Anyway**.

---

## 5 Key Highlights

### 1. Workspace Management: Organize Files Without Moving Originals
- **Zero-intrusion links**: Group scattered documents into workspaces. `⌫` removes only the list entry and `⌘Z` restores it. **Move to Trash** from the context menu deletes the file, updates every workspace list, and `⌘Z` can put the file back.
- **Native Finder feel**: Pin frequent workspaces to the top, reorder by dragging, add file notes, fix broken paths automatically, rename original files in place with `⌥↩`, **double-click column dividers to auto-fit widths**, hover rows for crisp quick-action buttons (Preview / Finder / AI), and preview any file instantly with `Space` (Quick Look).

### 2. Find Any File in 1 Second: Pinyin, Initials & Smart Filters
- **Type-to-filter**: Start typing directly inside the file list to filter immediately — supports full Chinese Pinyin and initials.
- **Power filters**:
  - `ext:pdf` or `ext:doc,wps`: filter by file extension
  - `all:keyword`: search across all workspaces at once
  - Space (AND), `|` (OR), `!` (exclude)

### 3. Recent History Archiving: Save What You Just Worked On
- Automatically aggregates recent files with escalating time-window fallback and **Recent Activity** sorting (`max(lastUsed, modified)`), plus quick **`Documents` / `Media` / `Code` / `All`** filter pills (defaulting to Documents).
- Drag files onto the left workspace sidebar to archive, or press `⌘S` to auto-generate a smart workspace name from keywords or filenames. One-click restore (`⇧⌘R`) is also available for recent Word / Excel / PPT / PDF files.

### 4. Built-in AI Assistant (Gemini and Grok): Drop Files & Ask Away
- **Ask anywhere**: Deep-dive in the multi-session AI workbench, or summon the standalone **Quick Chat** floating window anytime with `Ctrl+Alt+Space`. Switch Gemini / Grok, the model, and thinking depth from the chat bar.
- **Effortless context**: Drag and drop files or images anywhere in the chat, or paste screenshots with `⌘V`. Images and PDFs are sent to the provider you are using.
- **Read links beside the chat**: Links in answers and citations open in a right-hand preview, mobile layout by default, with a desktop switch and an option to open in the system browser. The conversation column makes room while the preview is open.
- **Long sessions**: A question rail stays on the left. Switching history does not reparse unchanged messages. Crossing providers can attach a summary or switch directly.
- **Global search, in-chat find & 7-day Trash**: Press `⌘K` to search across all AI session titles, messages, and attachments and jump straight to the first match; press `⌘F` inside a session for `1/N` orange active-match highlighting; deleted sessions move to a 7-day "Recently Deleted" list with instant `⌘Z` undo.
- **Rich rendering, export & updates**: Mermaid diagrams (streaming-safe with retry), KaTeX math, highlighted code, adaptive wide tables with `1:1` toggle, video cards, follow-up suggestions, and **full-session export to Markdown (cross-platform `## 目录`, explicit anchors & clean outline hierarchy) or paginated A4 vector PDF (high-contrast 2-up charts + UTF-16BE bookmarks, excluding thinking blocks)**. Gemini and Grok secrets stay in the login keychain, not in session files. Built-in **GitHub Releases auto-updater** lets you download and overwrite-install new releases in one click.

### 5. Dual Themes & Keyboard-First Workflow
- **Refined desktop UX**: Features **Antigravity-style sidebar hover preview cards** (instant warm-glide across sibling items), **unified macOS Settings-style dialogs**, **titlebar double-click maximize/restore**, exact window geometry persistence, and snappy `350ms` tooltips with right-aligned context-menu shortcuts.
- **Dual themes**: Built-in **GitHub Light** and **JetBrains IDEA Dark** themes with system-sync and scheduled auto-switching, plus live UI font scaling (12–20px).
- **Hold `⌘` cheat badges**: Hold `⌘` to reveal `⌘1~⌘9` (switch workspaces or AI sessions) and `⌘N` badges; toggle the main window globally with `Ctrl+Cmd+W`.

---

## Screenshots

### Workspace Management (Light / Dark)
<p align="center">
  <img src="docs/screenshots/workspace-light.jpg" width="49%" alt="Workspace Management - GitHub Light" />
  <img src="docs/screenshots/workspace-dark.jpg" width="49%" alt="Workspace Management - IDEA Dark" />
</p>

### Recent History & Quick Archiving
<p align="center">
  <img src="docs/screenshots/history-light.jpg" width="49%" alt="Recent History - GitHub Light" />
  <img src="docs/screenshots/history-dark.jpg" width="49%" alt="Recent History - IDEA Dark" />
</p>

### AI Knowledge Assistant (Minimap + Rich Media)
<p align="center">
  <img src="docs/screenshots/ai-light.jpg" width="49%" alt="AI Assistant - GitHub Light" />
  <img src="docs/screenshots/ai-dark.jpg" width="49%" alt="AI Assistant - IDEA Dark" />
</p>

### Preferences
<p align="center">
  <img src="docs/screenshots/settings-appearance.png" width="49%" alt="Settings - Appearance" />
  <img src="docs/screenshots/settings-session.jpg" width="49%" alt="Settings - Session" />
</p>
<p align="center">
  <img src="docs/screenshots/settings-system.jpg" width="49%" alt="Settings - System & Hotkeys" />
  <img src="docs/screenshots/settings-ai.png" width="49%" alt="Settings - AI & Models" />
</p>

---

## Essential Shortcuts

| Category | Shortcut | Action |
| :--- | :--- | :--- |
| **Global** | `Ctrl+Cmd+W` | Show / hide main window (customizable) |
| | `Ctrl+Alt+Space` | Toggle Quick Chat floating window (customizable) |
| | Double-click titlebar | Maximize / restore main window |
| **Navigation** | `⌃Tab` / `⇧⌘1~3` | Switch between Workspaces / History / AI Assistant |
| | `⌘1 ~ ⌘9` | Jump to workspace or AI session 1–9 (hold `⌘` for badges) |
| | `↑ / ↓` | Previous / next workspace or AI session (`⌥⌘↑/↓` inside AI input) |
| **Files & Search** | `⌘F` / Type directly | Search or instant-filter files (Pinyin, `ext:`, `all:`) |
| | `Space` / `↩` / `⌘↩` | Quick Look / Open file / Reveal in Finder |
| | `⌘C` / `⇧⌘C` | Copy files / Copy paths |
| | Double-click divider | Auto-fit table column width |
| | `⌘S` / `⌫` / `⌘Z` | Save as new workspace / Remove entry / Undo |
| **AI Chat** | `↩` / `⇧↩` | Send message / New line |
| | `⌘K` / `⌘F` | Global AI session search / Find in current session (`Esc` closes) |
| | `⌘Z` | Restore recently deleted AI session (from 7-day Trash) |
| | `⌘V` / Drag & Drop | Paste or drop images/files anywhere as attachments |
| | Click a link | Open a side preview (Esc closes it) |
| | `⌘ + Click chip` | Send follow-up suggestion immediately (click to edit) |

Press `⌘?` inside the app for the complete shortcut reference.

---

<details>
<summary>Developer Build & Automated Release (click to expand)</summary>

Requires macOS 13+ and Xcode Command Line Tools (Swift 5.9+):

```bash
# Run all 15 automated test suites & regression gates
swift run --build-system native WorkspaceManagerCoreTestRunner

# Build Universal Binary (.app + .dmg)
bash scripts/build_universal.sh
```

Build outputs are placed in `dist/`. Pushing a `v*` tag triggers `.github/workflows/release.yml` to build and publish a GitHub Release automatically.

</details>
