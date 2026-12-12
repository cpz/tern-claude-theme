import { relative, resolve, isAbsolute } from "node:path";
import type { ExtensionContext, ExtensionFactory } from "@oh-my-pi/pi-coding-agent";
import { nativeRendering, signal } from "@oh-my-pi/pi-tui";
import { jsx } from "@oh-my-pi/pi-tui/jsx-runtime";

// The window plugin can inspect the current dock, not omp's history or process.
// Publish only presentation data, scoped to this pane. Never write it to a shared file.
const extension: ExtensionFactory = pi => {
	const widget = "tern-claude-session";
	const snapshot = signal("");
	let outputs: string[] = [];
	let connectors: string[] = [];
	let session: string | undefined;
	let main = true;

	function publish(ctx: ExtensionContext) {
		if (!main || session !== ctx.sessionManager.getSessionId()) return;
		const usage = ctx.getContextUsage();
		snapshot.set(JSON.stringify({
			tokens: usage?.tokens,
			limit: usage?.contextWindow ?? ctx.model?.contextWindow,
			model: ctx.model?.name,
			connectors,
			outputs,
		}));
	}

	function mount(ctx: ExtensionContext) {
		if (ctx.mode !== "tui" || !main || ctx.agent?.kind === "sub") return;
		const id = ctx.sessionManager.getSessionId();
		if (id !== session) outputs = [];
		session = id;
		ctx.ui.setWidget(widget, () => {
			if (!nativeRendering()) return;
			connectors = [...new Set(pi.getAllTools().flatMap(t => t.mcpServerName ? [t.mcpServerName] : []))].sort();
			publish(ctx);
			return jsx("col", {
				role: "claude.chapters.identity", title: id, hidden: true,
				children: jsx("text", { role: "claude.session.data", text: snapshot }, "data"),
			}, "identity");
		}, { placement: "belowEditor" });
	}

	pi.on("session_start", (_, ctx) => mount(ctx));
	pi.on("session_switch", (_, ctx) => mount(ctx));
	pi.on("session_tree", (_, ctx) => { outputs = []; mount(ctx); });
	pi.on("session_clear", (_, ctx) => { outputs = []; mount(ctx); });
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		main = agentId === undefined;
		if (main) mount(ctx);
		else ctx.ui.setWidget(widget, undefined);
	});
	pi.on("tool_result", (event, ctx) => {
		if (event.isError || event.toolName !== "write" || !session || ctx.agent?.kind === "sub") return;
		const path = event.input.path;
		if (typeof path !== "string" || /:\/\/|[\x00-\x1f]/.test(path)) return;
		const name = relative(ctx.cwd, resolve(ctx.cwd, path));
		if (!name || isAbsolute(name) || /^\.\.(?:[\\/]|$)/.test(name) || name.length > 512) return;
		outputs = [name, ...outputs.filter(file => file !== name).slice(0, 11)];
		publish(ctx);
	});
	pi.on("turn_end", (_, ctx) => publish(ctx));
	pi.on("agent_end", (_, ctx) => publish(ctx));
	pi.on("session_compact", (_, ctx) => publish(ctx));
};

export default extension;
