# Claude-style Tern

Claude Desktop-inspired workspaces for **Tern + omp**. A projects sidebar, separate Model and Effort controls, and two layouts: spacious **Chat** or compact **Code**. Both come in light and dark. No Claude Desktop install needed.

![Dark Chat preset in Tern: projects on the left, a conversation and roomy composer on the right](assets/chat-dark.png)

## Install

You need [Tern](https://docs.stencil.so/tern/guide/getting-started.md), [omp](https://github.com/can1357/oh-my-pi), Git, and [PowerShell 7+](https://learn.microsoft.com/powershell/scripting/install/installing-powershell).

```powershell
git clone https://github.com/cpz/tern-claude-theme.git
cd tern-claude-theme
pwsh -NoProfile -File ./Install.ps1 -Workspace Chat
```

In Tern, run **Reload settings** (`Ctrl+Shift+F5` on Windows/Linux), or restart Tern. On first install, start a new omp session to load the Effort extension.

**Prefer Code?** Use `-Workspace Code` on the last line. **Already installed?** Run `git pull --ff-only` in the same folder and rerun that line with your preferred preset.

## Chat or Code

**Chat** has a roomy prompt card and a welcome screen. **Code** keeps the input compact and puts Model and Effort underneath.

![Light Code preset with the compact composer and the Faster to Smarter Effort slider open](assets/code-light.png)

- **Projects** are Tern sessions. Click **+** beside the heading to choose a folder and name. **New** opens another tab in the current project.
- **Model** opens omp’s model picker. **Effort** previews the supported levels as you drag and applies the selection on release. **Esc** cancels.
- **Widgets** is the bottom-panel icon beside Settings. It can restore the widget bar even after you hide it.

## In motion

**Switch projects**

![Tern slides between Notebook and Studio, each with its own draft](assets/project-switch.gif)

**Adjust Effort**

![The Effort slider previews levels while dragging and applies Extra high on release](assets/effort-slider.gif)

<details>
<summary>Install details</summary>

The installer selects both palettes, Rail, side tabs and Reader, and enables work and reasoning folds. It preserves unrelated settings and your system/light/dark appearance preference. Use `-ConfigDir` for a different Tern profile or `-OmpAgentDir` for a different omp profile.

If the widget bar is hidden, use **New project…** from the command palette. On a remote host or with plugins disabled, use Tern’s native **New session** instead.

</details>

Screenshots and recordings show demo sessions in Tern. Independent theme, not affiliated with Anthropic or Stencil. [Tern custom theme guide](https://docs.stencil.so/tern/guides/themes.md).

## License

[MIT](LICENSE)
