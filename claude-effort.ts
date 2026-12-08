import { getSupportedEfforts } from "@oh-my-pi/pi-catalog/model-thinking";
import type { ExtensionContext, ExtensionFactory } from "@oh-my-pi/pi-coding-agent";
import { nativeRendering } from "@oh-my-pi/pi-tui";
import { jsx } from "@oh-my-pi/pi-tui/jsx-runtime";

const widget = "tern-claude-effort";

const extension: ExtensionFactory = pi => {
	let viewingChild = false;
	let selecting = false;

	function mount(ctx: ExtensionContext) {
		ctx.ui.setWidget(widget, viewingChild ? undefined : () => nativeRendering() ? jsx("button", {
			role: "claude.effort",
			text: "Effort",
			title: "Thinking effort",
			variant: "ghost",
			actions: { click: "effort.open" },
			onAction: async (action: string) => {
				const model = ctx.model;
				if (action !== "effort.open" || selecting || viewingChild || !model?.reasoning) return;
				const levels = ["off", "auto", ...getSupportedEfforts(model)] as const;
				const entry = ctx.sessionManager.getBranch().findLast(item => item.type === "thinking_level_change");
				const current = entry?.configured === "auto" ? "auto" : pi.getThinkingLevel() ?? "off";
				selecting = true;
				try {
					const choices = levels.map(level => level === "xhigh" ? "Extra high" : level[0].toUpperCase() + level.slice(1));
					const choice = await ctx.ui.select("Effort", choices, {
						initialIndex: Math.max(0, levels.findIndex(level => level === current)),
						selectionMarker: "radio",
					});
					const level = choice === undefined ? undefined : levels[choices.indexOf(choice)];
					if (level !== undefined && !viewingChild && ctx.model === model) {
						// The runtime also accepts the configured selector "auto".
						pi.setThinkingLevel(level as Parameters<typeof pi.setThinkingLevel>[0]);
					}
				} finally {
					selecting = false;
				}
			},
		}) : undefined, { placement: "belowEditor" });
	}

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode === "tui") mount(ctx);
	});
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		viewingChild = agentId !== undefined;
		mount(ctx);
	});
};

export default extension;
