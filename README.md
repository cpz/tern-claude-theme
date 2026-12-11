# Claude Desktop-inspired theme for Tern

Claude Code and Chat presets for Tern, each in light and dark. They use Tern's native controls and do not require Claude Desktop.

Run from this checkout with PowerShell 7 or later:

```powershell
pwsh -NoProfile -File ./Install.ps1                    # Code
pwsh -NoProfile -File ./Install.ps1 -Workspace Chat    # Chat and Home
```

Restart Tern or run **Reload settings** (`Ctrl+Shift+F5` on Windows/Linux).
The installer selects both palettes for the chosen workspace, Rail, side tabs and Reader, and
folds work and reasoning. It preserves unrelated settings and the choice of
system, light or dark appearance. It also installs the Effort UI extension in
the default omp profile. For a different profile, pass `-OmpAgentDir`; `-ConfigDir`
overrides `TERN_CONFIG_DIR`. Restart existing omp sessions to load the extension.

Click **+** beside **Projects** to open the **New project** dialog.
Paste a local folder path or use **Browse** to navigate inside the dialog.
The project takes the folder's name unless you enter your own.
**Create project** opens the first tab in that folder. **Projects** switches
sessions; **New** opens a tab in the current project.
If the widget bar is hidden, use **New project…** from the command palette
(`Ctrl+Shift+P` on Windows/Linux, `Cmd+K` on macOS). On a remote host or
with plugins disabled, use Tern's built-in **New session** instead.
Stencil account, Files, Inbox, and Settings sit at the bottom.
Open **Files** and click **Show/hide widget bar** (the bottom-panel icon in
the Files toolbar) to turn the widget bar off or back on.

The rail and chat move together when you show or hide the sidebar. Project
groups unfold in place. Switching projects slides the workspace in from the
direction of the selected project, even with the widget bar hidden.

Code uses a compact editor above the model and effort row. Chat uses a
single prompt card and a smaller welcome layout for a new session. Both use a
centered 768px reading column by default; Tern's **Chat width → Full width**
still expands them to fit the pane. **Model** opens omp's model picker (`Alt+P`).
The effort button shows the active level. Its popover is a single **Faster ↔
Smarter** slider that snaps to levels supported by the active model. The title
rolls in the direction you drag, and the fill changes color with it. Releasing
applies the level. Extra high and Max add a moving ripple. Use arrow keys to
move the slider. `/effort` opens omp’s built-in list, and `Shift+Tab` cycles effort.
When viewing a subagent, omp's existing model/effort controls remain in use.
An unsplit chat uses the window controls without a separate draggable pane
header. Split panes keep Tern's own controls.

The theme also gives model selection (including first-run setup), Settings and
context menus an opaque surface that matches the selected appearance.
Menus, dialogs, tool details, drag targets, image attachments and the Chat
welcome use Claude-style motion. The working indicator uses a breathing halo;
Tern still owns its state and renders streamed text.

The visual references are Claude Desktop's Code, Chat, and Home screens and the installed Windows renderer. Code blocks and omp tool previews share the built-in **Claude Light / Claude Dark** syntax colors instead of inheriting omp's base theme. The theme uses Anthropic fonts if present locally and system fallbacks otherwise. Tern's controls use different markup, so this is a port, not a direct import of the app bundle. No original app assets are included in this repository.

Not affiliated with Anthropic or Stencil. See [Tern custom themes](https://docs.stencil.so/tern/guides/themes.md).
