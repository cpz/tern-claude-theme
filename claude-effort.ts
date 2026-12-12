import { getSupportedEfforts } from "@oh-my-pi/pi-catalog/model-thinking";
import type { ExtensionContext, ExtensionFactory } from "@oh-my-pi/pi-coding-agent";
import { computed, isUiNode, nativeRendering, signal } from "@oh-my-pi/pi-tui";
import { decodeInput } from "@oh-my-pi/pi-tui/driver/input/decoder";
import { jsx } from "@oh-my-pi/pi-tui/jsx-runtime";

const widget = "tern-claude-effort";
const labels: Readonly<Record<string, string>> = {
	off: "Off",
	auto: "Auto",
	minimal: "Minimal",
	low: "Low",
	medium: "Medium",
	high: "High",
	xhigh: "Extra high",
	max: "Max",
};

const extension: ExtensionFactory = pi => {
	function mount(ctx: ExtensionContext) {
		ctx.ui.setWidget(widget, () => {
			if (!nativeRendering()) return;
			const model = signal(ctx.model);
			const current = signal("off");
			const open = signal(false);
			const preview = signal<string | undefined>(undefined);
			const displayed = computed(() => preview() ?? current());
			function close() {
				preview.set(undefined);
				open.set(false);
			}
			const levels = computed(() => {
				const value = model();
				return value?.reasoning ? ["off", "auto", ...getSupportedEfforts(value)] : [];
			});
			const items = computed(() => levels().map(id => ({ id, label: labels[id] ?? id })));
			const manager = ctx.sessionManager;
			let leaf: string | null | undefined;
			let automatic = false;

			function refresh() {
				if (model.peek() !== ctx.model) {
					close();
					model.set(ctx.model);
				}
				const tip = manager.getLeafId();
				if (tip !== leaf) {
					let entry = manager.getLeafEntry();
					while (entry && entry.id !== leaf && entry.type !== "thinking_level_change") {
						entry = entry.parentId === null ? undefined : manager.getEntry(entry.parentId);
					}
					if (!entry || entry.id !== leaf) {
						automatic = entry?.type === "thinking_level_change" && entry.configured === "auto";
					}
					leaf = tip;
				}
				current.set(automatic ? "auto" : pi.getThinkingLevel() ?? "off");
			}

			function pick(level: string | undefined) {
				if (level === undefined || model.peek() !== ctx.model || !levels().includes(level)) return;
				// The runtime also accepts the configured selector "auto".
				pi.setThinkingLevel(level as Parameters<typeof pi.setThinkingLevel>[0]);
				preview.set(undefined);
				refresh();
			}

			refresh();
			const node = jsx("col", {
				role: "claude.effort",
				hidden: () => levels().length === 0,
				actions: () => open() ? { outside: "effort.dismiss" } : undefined,
				onAction: (action: string) => {
					if (action === "effort.dismiss" || (action === "effort.toggle" && open.peek())) close();
					else if (action === "effort.toggle") {
						refresh();
						open.set(true);
					}
				},
				children: [
					jsx("button", {
						role: "claude.effort.trigger",
						title: "Effort",
						text: () => labels[current()] ?? current(),
						variant: "quiet",
						actions: { click: "effort.toggle" },
					}, "trigger"),
					() => open() ? jsx("picker", {
						role: "claude.effort.popover",
						title: () => `Effort · ${labels[displayed()] ?? displayed()}`,
						size: "md",
						density: "snug",
						anchor: "composer",
						preview: "none",
						modal: false,
						query: null,
						confirm: null,
						level: () => ({
							label: "Effort",
							value: displayed(),
							steps: items(),
						}),
						onAction: (action: string, event: { value?: string }) => {
							if (action === "level") pick(event.value);
							else if (action === "close" || action === "cancel") close();
						},
					}, "popover") : undefined,
				],
			});
			if (!isUiNode(node)) return;
			const unbind = ctx.ui.onTerminalInput(raw => {
				if (!open.peek()) return;
				const [event] = decodeInput(raw);
				if (event?.type !== "key") return;
				const { id } = event.key;
				if (id === "escape" || id === "enter") {
					if (id === "enter") pick(preview.peek());
					close();
				} else if (id === "up" || id === "down" || id === "left" || id === "right") {
					const choices = levels();
					const index = choices.indexOf(displayed());
					const delta = id === "up" || id === "left" ? -1 : 1;
					preview.set(choices[Math.max(0, Math.min(choices.length - 1, index + delta))]);
				} else return;
				return { consume: true };
			});
			// omp's extension API doesn't emit model/effort changes (including Shift+Tab).
			const timer = setInterval(refresh, 300).unref();
			node.onDispose(() => {
				clearInterval(timer);
				unbind();
			});
			return node;
		}, { placement: "belowEditor" });
	}

	pi.on("session_start", (_event, ctx) => {
		if (ctx.mode === "tui") mount(ctx);
	});
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		if (agentId === undefined) mount(ctx);
		else ctx.ui.setWidget(widget, undefined);
	});
};

export default extension;
