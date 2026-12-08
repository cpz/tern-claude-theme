# Claude Desktop-inspired theme for Tern

Two opt-in CSS themes for Tern: `claude-code` (light) and `claude-code-dark` (dark). Both keep Tern's controls and layout; they do not depend on Claude Desktop being installed.

1. Copy both files from [`themes/`](themes/) into Tern's `themes` directory, next to its `settings.json`. On Windows the default is `%APPDATA%\Tern\themes`; Settings → Advanced shows the active config location.
2. In Tern, select each theme in **Settings → Appearance → Theme**, or open **Change theme** (`Ctrl+Shift+M` on Windows/Linux, `Ctrl+Cmd+T` on macOS).
3. For the Code-tab look, choose **Reader** chat style and put tabs on the side. Tern's shell, agent picker and file/diff panes remain Tern's.

The visual reference is the installed Windows Claude Desktop **6.28899.6.0** renderer, not a reconstruction from a screenshot alone. The palette uses the desktop sidebar surfaces and clay accent, and the composer and response typography follow the renderer's 14px radius and 16px / 1.5 response metrics. Controls are mapped to Tern CSS variables with separate legible accent fills. Anthropic Serif is used only if available locally; Georgia/Times are fallbacks. No app CSS bundle, fonts, icons, executable, or account data are redistributed.

Not affiliated with Anthropic or Stencil. See [Tern custom themes](https://docs.stencil.so/tern/guides/themes.md).
