# Claude-style Tern

Claude Desktop-inspired workspaces for **Tern + omp**. A projects sidebar, separate Model and Effort controls, and two layouts: spacious **Chat** or compact **Code**. Both come in light and dark. No Claude Desktop install needed.

![Dark Chat preset in Tern: projects on the left, a conversation and roomy composer on the right](assets/chat-dark.png)

## Install

On **Windows, macOS or Linux**, install [Tern](https://docs.stencil.so/tern/guide/getting-started.md), [omp](https://github.com/can1357/oh-my-pi) (Tern can manage it for you), Git and [Python 3.10+](https://www.python.org/downloads/). No PowerShell 7 or pip packages required.

```shell
git clone https://github.com/cpz/tern-claude-theme.git
cd tern-claude-theme
python3 install.py --workspace Chat
```

**Windows:** Use `py -3 install.py --workspace Chat` for the last line.

In Tern's command palette, run **Reload settings**, or restart Tern. Then open a **new omp session** to load the composer and session extensions.

**Prefer Code?** Use `--workspace Code`. **Updating?** Run `git pull --ff-only` in the same folder and repeat the install command.

## Chat or Code

**Chat** has a roomy prompt card and a welcome screen with the original omp logo. **Code** keeps the input compact and puts Model and Effort underneath.

![Light Code preset with the searchable Model menu open and a separate Effort button](assets/code-light.png)

- **Projects** are Tern sessions. Click **+** beside the heading to choose a folder and name. **New** opens another tab in the current project.
- [**Model**](assets/model-picker.png) opens a searchable menu with omp’s models, providers, and roles. When there’s room, the **Frontier** chart sits beside the list.
- **Effort** previews the supported levels as you drag and applies the selection on release. **Esc** cancels.
- **Widgets** is the bottom-panel icon beside Settings. It can restore the widget bar even after you hide it.
- [**Back to latest**](assets/jump-to-latest.png) is the down arrow above the composer when you scroll up in a long chat.
- [**Image attachments**](assets/attachments.png) appear as thumbnails when dropped onto the composer’s **Attach** target. Click a thumbnail to open Tern’s annotator.
- [**Inline commands**](assets/inline-commands.png): Type `/` in the composer to search omp’s commands without opening Tern’s command palette.
- [**Message actions**](assets/message-actions.gif): Copy stays visible on the latest reply. Hover over earlier messages to reveal their actions.
- [**Bash preview**](assets/shell-preview.png): Click **Pseudo** to see the raw command, or **Expand** to read the full script.
- [**Find in scrollback**](assets/terminal-find.png): Search terminal output with `Enter` and `Shift+Enter` to step through matches. On narrow windows the controls wrap below the query.

## Your workspace

Next to **Projects**, the filter opens **Switch project or chat…**. Pin a project, mark a chat unread or find agents waiting for you. The side-panel button opens **Session** beside the current pane without moving your cursor. Both commands also work from the command palette.

- **Session** shows the checkout, context usage, Git changes, recent files written by omp, background tasks, local browser previews and MCP connectors when available. Choose **Cards** to customize it. **Check PR and CI** queries GitHub only on click and requires a signed-in `gh`. **Minimize or restore pane** floats a split as a live preview.
- **Plan** expands real omp todo steps. A turn with work shows a recap and an optional follow-up draft. No extra model call.
- **+** stages file references or text for your next ordinary prompt and offers skills, templates and `/btw`. **Ask in side chat** can quote selected chat text in an empty composer. You review and send it.
- **Queue a message…** or `/hold` keeps text drafts in memory for this session. Swipe a draft up or down one place, or use the arrows. Edit, remove or **Send now**. They never send automatically. Existing omp messages retain their native steering, follow-up and Edit behavior.
- **Transcript view…** switches all Tern chats between Normal, Thinking and Verbose. `Ctrl+Alt+O` cycles the views without taking over `Ctrl+O` in the terminal. **Toggle reduced motion** quiets theme animations. Effort’s arrow keys preview a level; Enter applies it and Escape discards the preview.
- **Pin chapter…** saves selected text or a recent message. **Session chapters…** opens a searchable outline with read-only previews, rename, copy and removal. Previews never change your chat branch. Pins store up to 16 KiB of plain text each in Tern’s local plugin data; don’t pin secrets.

## In motion

New prompts spring into place. Switching chats or projects shows the conversation immediately, without sliding the workspace or fading in old replies.

**Switch projects**

![Switching between Notebook and Studio in Tern keeps each conversation and its draft in place](assets/project-switch.gif)

**Adjust Effort**

![The Effort slider previews levels while dragging and applies Extra high on release](assets/effort-slider.gif)

**Reveal tool output**

![An inline tool row expands to show its command, output, and completion status](assets/tool-details.gif)

<details>
<summary>Install details</summary>

The installer selects both palettes, Rail, side tabs and Reader, and enables work and reasoning folds on first install. It turns off dimming for unfocused panes unless you already set a value. Updates preserve your transcript mode, unrelated settings and the system/light/dark appearance preference.

| Platform | Default Tern configuration directory |
| --- | --- |
| Windows | `%APPDATA%\Tern` |
| macOS | `~/Library/Application Support/Tern` |
| Linux | `$XDG_CONFIG_HOME/tern` or `~/.config/tern` |

It honors `TERN_CONFIG_DIR` and uses `omp config path` to find the active omp profile. With Tern-managed omp off `PATH`, it uses the default agent directory (`~/.omp/agent`, or the configured `PI_CONFIG_DIR` / `PI_CODING_AGENT_DIR`). For a custom Tern directory or a separately launched omp profile, pass `--config-dir PATH` or `--omp-agent-dir PATH`.

If the widget bar is hidden, use **New project…** from the command palette. On a remote host or with plugins disabled, use Tern’s native **New session** instead.

**iOS / Android:** Copy all four CSS files from `themes/` to the [Themes folder on the device](https://docs.stencil.so/tern/guides/themes.md#where-themes-live) and choose the palette in Tern. The desktop project controls and the omp extension are not installed on the device.

</details>

Screenshots and recordings show demo sessions in Tern. Independent theme, not affiliated with Anthropic or Stencil. [Tern custom theme guide](https://docs.stencil.so/tern/guides/themes.md).

## License

[MIT](LICENSE)
