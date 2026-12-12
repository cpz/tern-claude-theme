import { stat } from "node:fs/promises";
import { homedir } from "node:os";
import { basename, resolve } from "node:path";
import type { AutocompleteProviderFactory, ExtensionContext, ExtensionFactory } from "@oh-my-pi/pi-coding-agent";
import { isUiNode, nativeRendering, signal } from "@oh-my-pi/pi-tui";
import { jsx } from "@oh-my-pi/pi-tui/jsx-runtime";

const widget = "tern-claude-plus";
const queueCompose = "claude.queue.compose";
const addFile = "Reference a file…";
const addText = "Attach text…";
const useSkill = "Use a skill…";
const usePrompt = "Use a prompt template…";
const sideQuestion = "Ask a side question…";
const queueMessage = "Queue a message…";
const removeContext = "Remove context…";

interface Attachment {
	id: number;
	label: string;
	kind: "file" | "text";
	value: string;
}

// Quoting alone does not stop omp from recognizing @files, /skill: tokens,
// model selectors, secret references or media markers in submitted text.
// A JSON string keeps the original value recoverable without activating them.
function literal(value: string): string {
	return JSON.stringify(value).replace(/[@/$^\[#]/g, char => `\\u${char.charCodeAt(0).toString(16).padStart(4, "0")}`);
}

function filePath(input: string, cwd: string): string {
	let path = input.trim();
	if (path.length > 1 && (path[0] === '"' || path[0] === "'") && path.endsWith(path[0]!)) {
		path = path.slice(1, -1);
	}
	if (/^~[/\\]/.test(path)) return resolve(homedir(), path.slice(2));
	return resolve(cwd, path);
}

const extension: ExtensionFactory = pi => {
	const attachments = signal<readonly Attachment[]>([]);
	let nextId = 0;
	let mounted: AbortController | undefined;
	let sessionId: string | undefined;
	let autocomplete: Parameters<AutocompleteProviderFactory>[0] | undefined;
	let observingAutocomplete = false;

	function mount(ctx: ExtensionContext) {
		if (ctx.mode !== "tui") return;
		mounted?.abort();
		mounted = undefined;
		const id = ctx.sessionManager.getSessionId();
		if (id !== sessionId) {
			attachments.set([]);
			sessionId = id;
		}

		if (nativeRendering() && !observingAutocomplete) {
			observingAutocomplete = true;
			// Observe the live composer catalog without changing completion behavior.
			// It also knows about legacy .omp/prompts and custom file commands.
			ctx.ui.addAutocompleteProvider(provider => {
				autocomplete = provider;
				return provider;
			});
		}

		ctx.ui.setWidget(widget, () => {
			if (!nativeRendering()) return;
			const lifetime = new AbortController();
			const dialog = { signal: lifetime.signal };
			const active = () => !lifetime.signal.aborted && ctx.sessionManager.getSessionId() === id;
			let menuOpen = false;

			function remove(id: number) {
				attachments.set(attachments.peek().filter(item => item.id !== id));
			}

			function add(kind: Attachment["kind"], label: string, value: string) {
				if (!active() || attachments.peek().some(item => item.kind === kind && item.value === value)) return;
				attachments.set([...attachments.peek(), { id: ++nextId, kind, label, value }]);
			}

			async function referenceFile() {
				const input = await ctx.ui.input("Reference a local file · absolute or relative path", "./notes.md", dialog);
				if (!active() || !input?.trim()) return;
				const path = filePath(input, ctx.sessionManager.getCwd());
				const entry = await stat(path).catch(() => undefined);
				if (!active()) return;
				if (!entry?.isFile()) {
					ctx.ui.notify("Choose an existing file in this workspace or enter its absolute path.", "warning");
					return;
				}
				add("file", basename(path).replace(/\p{Cc}/gu, "�"), path);
			}

			function draftCommand(command: string) {
				if (!active()) return;
				// Even whitespace or a native image/paste chip is part of the draft.
				if (ctx.ui.getEditorText() !== "") {
					ctx.ui.notify(`Your draft is unchanged. Open ${command} from an empty composer.`, "info");
					return;
				}
				ctx.ui.setEditorText(`${command} `);
			}

			async function chooseCommand(kind: "skill" | "prompt") {
				const available = pi.getCommands();
				const options = new Map<string, string | undefined>();
				for (const command of available) {
					if (command.source === kind) options.set(`/${command.name}`, command.description);
				}
				if (kind === "prompt") {
					const completion = autocomplete?.trySyncSlashCompletion?.("/")
						?? await autocomplete?.getSuggestions(["/"], 0, 1, lifetime.signal);
					const occupied = new Set(available.filter(command => command.source !== "prompt").map(command => command.name));
					for (const option of completion?.items ?? []) {
						if (option.iconName === "prompt" && !occupied.has(option.value)) {
							options.set(`/${option.value}`, option.description);
						}
					}
				}
				if (!active()) return;
				if (options.size === 0) {
					ctx.ui.notify(kind === "skill" ? "No skill commands are enabled here." : "No prompt templates are available here.", "info");
					return;
				}
				const selected = await ctx.ui.select(
					kind === "skill" ? "Skills" : "Prompt templates",
					Array.from(options, ([label, description]) => ({ label, description })).sort((a, b) => a.label.localeCompare(b.label)),
					dialog,
				);
				if (!active() || !selected || !options.has(selected)) return;
				// An alias or another extension can shadow a file-based template.
				// Never stage a different command under the template's name.
				if (kind === "prompt" && autocomplete?.trySyncSlashCompletion?.(selected)?.items.some(
					item => item.value === selected.slice(1) && item.iconName !== "prompt" && item.iconName !== "mcp",
				)) {
					ctx.ui.notify(`${selected} is shadowed by another command.`, "warning");
					return;
				}
				draftCommand(selected);
			}

			async function openMenu() {
				if (menuOpen || !active()) return;
				menuOpen = true;
				try {
					const selection = await ctx.ui.select("Composer +", [
						{ label: addFile, description: "Add a local path without reading the file" },
						{ label: addText, description: "Add entered or pasted text to the next chat message" },
						{ label: useSkill, description: "Prepare a native skill command in an empty composer" },
						{ label: usePrompt, description: "Prepare a native prompt command in an empty composer" },
						{ label: sideQuestion, description: "Draft /btw in an empty composer; you send it" },
						{ label: queueMessage, description: "Write a separate draft to hold for later" },
						...(attachments.peek().length ? [{ label: removeContext, description: "Remove a staged file or text attachment" }] : []),
					], dialog);
					if (!active()) return;
					switch (selection) {
						case addFile:
							await referenceFile();
							break;
						case addText: {
							const text = await ctx.ui.editor("Attach text to the next chat message", "", dialog);
							if (text?.trim()) add("text", `Text · ${text.length} chars`, text);
							break;
						}
						case useSkill:
							await chooseCommand("skill");
							break;
						case usePrompt:
							await chooseCommand("prompt");
							break;
						case sideQuestion:
							draftCommand("/btw");
							break;
						case queueMessage:
							pi.events.emit(queueCompose, undefined);
							break;
						case removeContext: {
							const options = new Map(attachments.peek().map(item => [`${item.id}. ${item.label}`, item.id]));
							const selected = await ctx.ui.select("Remove an attachment", [...options.keys()], dialog);
							const id = selected && options.get(selected);
							if (id && active()) remove(id);
							break;
						}
					}
				} finally {
					menuOpen = false;
				}
			}

			const node = jsx("row", {
				role: "claude.plus",
				align: "center",
				gap: "xs",
				onAction: (action: string) => {
					if (!active()) return;
					if (action === "plus.open") {
						void openMenu().catch(() => {
							if (active()) ctx.ui.notify("Could not open Composer +.", "error");
						});
					} else if (action.startsWith("plus.remove:")) {
						remove(Number(action.slice("plus.remove:".length)));
					}
				},
				children: [
					jsx("button", {
						role: "claude.plus.trigger", title: "Add to your message", text: "+", variant: "quiet",
						actions: { click: "plus.open" },
					}, "trigger"),
					() => attachments().length > 0 ? jsx("row", {
						role: "claude.plus.chips",
						align: "center",
						gap: "xs",
						children: attachments().map(item => jsx("button", {
							role: "claude.plus.chip",
							title: `Remove ${item.label}`,
							text: `${item.label} ×`,
							variant: "quiet",
							actions: { click: `plus.remove:${item.id}` },
						}, String(item.id))),
					}, "chips") : undefined,
				],
			});
			if (!isUiNode(node)) return;
			mounted = lifetime;
			node.onDispose(() => {
				if (mounted === lifetime) mounted = undefined;
				lifetime.abort();
			});
			return node;
		}, { placement: "belowEditor" });
	}

	pi.on("input", (event, ctx) => {
		const pending = attachments.peek();
		if (
			!pending.length || !mounted || !nativeRendering() || event.source !== "interactive"
			|| ctx.sessionManager.getSessionId() !== sessionId
		) return;
		const text = event.text.trimStart();
		if (!text || /^(?:[!/]|[?](?![?])|>>|\${1,2}(?:\s|$))/.test(text)) return;
		// Don't reinterpret a bare slash-command shortcut as a chat message.
		if (text === event.text && !/\s/.test(text)) {
			const word = text.toLowerCase();
			if (/^(?:exit|quit|q)$/.test(word) || autocomplete?.trySyncSlashCompletion?.(`/${word}`)?.items.some(
				item => item.value.toLowerCase() === word,
			)) return;
		}
		const context = pending.map(item =>
			`${item.kind === "file" ? "Local file reference" : "Attached text"}: ${literal(item.value)}`,
		).join("\n");
		attachments.set([]);
		return { text: `${event.text}\n\nContext (quoted as JSON strings):\n${context}` };
	});

	pi.on("session_start", (_event, ctx) => mount(ctx));
	pi.on("session_switch", (_event, ctx) => {
		attachments.set([]);
		mount(ctx);
	});
	pi.on("session_clear", (_event, ctx) => {
		attachments.set([]);
		mount(ctx);
	});
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		if (ctx.mode !== "tui") return;
		if (agentId === undefined) mount(ctx);
		else {
			mounted?.abort();
			mounted = undefined;
			ctx.ui.setWidget(widget, undefined);
		}
	});
};

export default extension;
