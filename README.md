# Claude Desktop-inspired theme for Tern

Two opt-in CSS themes for Tern: `claude-code` (light) and `claude-code-dark` (dark). Both keep Tern's native controls and do not depend on Claude Desktop being installed.

Run from this checkout with PowerShell 7 or later:

```powershell
pwsh -NoProfile -File ./Install.ps1
```

Restart Tern or run **Reload settings** (`Ctrl+Shift+F5` on Windows/Linux).
The installer selects both Claude palettes, Rail, side tabs and Reader, and
folds work and reasoning. It preserves unrelated settings and the choice of
system, light or dark appearance. It honors `TERN_CONFIG_DIR`; pass `-ConfigDir`
to target a different installation explicitly.

In the rail, **Projects** are Tern sessions, and the rows inside each session
are its chats/tabs. **Switch session** (`Ctrl+Shift+Space` on Windows/Linux,
`Ctrl+Cmd+K` on macOS) and **New session** are the native project actions.
The theme uses the existing session headers, without adding or renaming projects.

In Reader, the transcript and composer span the chat pane with matching side
gutters. Prose and expanded activity stay left-aligned instead of stretching
on ultrawide windows.

The composer keeps omp's actions. The model picker and effort sit to the left
of Claude Code's arrow-shaped Send and ghost Stop. Click the model name
(`Alt+P` by default) or the effort label (`Shift+Tab`) to change them.

The theme also gives model selection (including first-run setup), Settings and
context menus an opaque surface that matches the selected appearance.

The visual reference is the installed Windows Claude Desktop **6.28899.6.0** renderer. The shell uses the Code workspace's surfaces and clay accent, and the composer and response typography follow its 14px radius and 16px / 1.5 metrics. Code blocks and omp tool previews share the built-in **Claude Light / Claude Dark** syntax colors instead of inheriting omp's base theme. Anthropic Serif is used only if available locally; Georgia/Times are fallbacks. Tern's controls use different markup, so this is a port, not a direct import of the app bundle. No original app assets are included in this repository.

Not affiliated with Anthropic or Stencil. See [Tern custom themes](https://docs.stencil.so/tern/guides/themes.md).
