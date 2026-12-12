import type { ExtensionContext, ExtensionFactory } from "@oh-my-pi/pi-coding-agent";
import { jsx, nativeRendering } from "@oh-my-pi/pi-tui";

interface Draft { id: string; text: string }
const widget = "tern-claude-held";

// Native steering/follow-up messages belong to omp. Hold only text the user
// explicitly queues here. Don't replay the native queue or flatten rich input.
const extension: ExtensionFactory = pi => {
	const drafts: Draft[] = [];
	let serial = 0;
	let session = "";
	let current: ExtensionContext | undefined;
	let expanded = true;
	let editing = false;
	let sending: Draft | undefined;
	let unsubscribe: (() => void) | undefined;

	function render(ctx: ExtensionContext) {
		if (current !== ctx) return;
		if (!drafts.length) return ctx.ui.setWidget(widget, undefined);
		ctx.ui.setWidget(widget, () => {
			if (!nativeRendering()) return;
			const control = (label: string, title: string, run: () => void, disabled = false) => jsx("button", {
				variant: "quiet", size: "sm", text: label, title, aria: title, disabled,
				actions: { click: "held.click" }, onAction: (act: string) => {
					if (act === "held.click" && !disabled && current === ctx) run();
				},
			});
			const header = control(`${expanded ? "⌄" : "›"} ${drafts.length} held · manual send`, "Toggle held messages", () => {
				expanded = !expanded;
				render(ctx);
			});
			const list = expanded && drafts.map((draft, index) => {
				const up = index > 0;
				const down = index + 1 < drafts.length;
				// Bind gestures to the row itself: generic drag events lose
				// the dragged item's id in pi-tui's action translation.
				return jsx("row", {
					role: "claude.held.item", gap: "xs", align: "center", motionKey: draft.id,
					actions: up || down ? { swipe: { up: up ? "held.up" : undefined, down: down ? "held.down" : undefined } } : undefined,
					onAction: (action: string) => {
						if (current !== ctx) return;
						if (action === "held.up") move(ctx, draft, index - 1);
						if (action === "held.down") move(ctx, draft, index + 1);
					},
					children: [
						up || down ? jsx("icon", { name: "grip", title: "Swipe up or down to move one position" }) : undefined,
						jsx("text", { text: draft.text.replace(/\s+/g, " "), title: draft.text, grow: 1, truncate: "end", wrap: "none" }),
						control("↑", "Move up", () => move(ctx, draft, index - 1), !up),
						control("↓", "Move down", () => move(ctx, draft, index + 1), !down),
						control("Edit", "Edit held message", () => void compose(ctx, draft), sending === draft),
						control(sending === draft ? "Sending…" : "Send now", "Send this message to omp", () => void send(ctx, draft), !!sending),
						control("×", "Remove held message", () => remove(ctx, draft), sending === draft),
					],
				}, draft.id);
			});
			return jsx("col", {
				role: "claude.held", gap: "xs", children: [
					header,
					list ? jsx("col", { role: "claude.held.list", gap: "xs", children: list }, "list") : undefined,
				],
			});
		}, { placement: "aboveEditor" });
	}

	function move(ctx: ExtensionContext, draft: Draft, to: number) {
		const from = drafts.indexOf(draft);
		if (from < 0 || from === to || !Number.isInteger(to) || to < 0 || to >= drafts.length) return;
		drafts.splice(from, 1);
		drafts.splice(to, 0, draft);
		render(ctx);
	}

	function remove(ctx: ExtensionContext, draft: Draft) {
		const index = drafts.indexOf(draft);
		if (index < 0) return;
		drafts.splice(index, 1);
		render(ctx);
	}

	async function send(ctx: ExtensionContext, draft: Draft) {
		if (sending || editing || !drafts.includes(draft) || session !== ctx.sessionManager.getSessionId()) return;
		sending = draft;
		render(ctx);
		try {
			await pi.sendUserMessage(draft.text, { deliverAs: "steer" });
			if (sending === draft) {
				sending = undefined;
				remove(ctx, draft);
			}
		} catch (error) {
			if (ctx === current) ctx.ui.notify(`Couldn't send held message: ${String(error)}`, "error");
		} finally {
			if (sending === draft) {
				sending = undefined;
				if (current) render(current);
			}
		}
	}

	async function compose(ctx: ExtensionContext, draft?: Draft, initial?: string) {
		if (editing || ctx !== current || session !== ctx.sessionManager.getSessionId()) return;
		editing = true;
		try {
			const text = await ctx.ui.editor(draft ? "Edit held message" : "Hold message · send manually", draft?.text ?? initial);
			if (!text?.trim() || current !== ctx || session !== ctx.sessionManager.getSessionId()) return;
			if (draft) draft.text = text;
			else drafts.push({ id: `draft${++serial}`, text });
			expanded = true;
			render(ctx);
		} finally {
			editing = false;
		}
	}

	function activate(ctx: ExtensionContext) {
		if (ctx.mode !== "tui" || ctx.agent?.kind === "sub") return;
		const id = ctx.sessionManager.getSessionId();
		if (session !== id) { drafts.length = 0; sending = undefined; }
		session = id;
		current = ctx;
		unsubscribe ??= pi.events.on("claude.queue.compose", () => { if (current) return compose(current); });
		render(ctx);
	}
	pi.on("session_start", (_, ctx) => activate(ctx));
	pi.on("session_switch", (_, ctx) => activate(ctx));
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		if (agentId === undefined) activate(ctx);
		else { current = undefined; ctx.ui.setWidget(widget, undefined); }
	});
	pi.on("session_shutdown", () => { unsubscribe?.(); unsubscribe = undefined; current = undefined; });
	pi.registerCommand("hold", {
		description: "Queue a text draft for manual sending in Tern",
		handler: async (args, ctx) => {
			if (!current || !nativeRendering()) return ctx.ui.notify("Hold requires the main Tern chat.", "info");
			await compose(current, undefined, args);
		},
	});
};

export default extension;
