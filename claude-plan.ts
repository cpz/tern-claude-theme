import type { AssistantMessage } from "@oh-my-pi/pi-ai";
import type { ExtensionContext, ExtensionFactory, TodoPhase, TodoStatus } from "@oh-my-pi/pi-coding-agent";
import { computed, nativeRendering, type Signal, signal } from "@oh-my-pi/pi-tui";
import { jsx } from "@oh-my-pi/pi-tui/jsx-runtime";

const widget = "tern-claude-plan-recap";
const stepsPerPage = 6;

const statuses = {
	pending: { label: "Pending", mark: "○", tone: "muted" },
	in_progress: { label: "In progress", mark: "●", tone: "accent" },
	completed: { label: "Completed", mark: "✓", tone: "success" },
	abandoned: { label: "Dropped", mark: "–", tone: "warning" },
} as const satisfies Record<TodoStatus, { label: string; mark: string; tone: string }>;

interface Step {
	text: string;
	status: TodoStatus;
}

interface Plan {
	steps: Step[];
	completed: number;
	dropped: number;
	next?: Step;
}

interface Run {
	startedAt: number;
	todoLeaf: string | null;
	plan?: Plan;
	tools: number;
	failures: number;
	failedTools: Map<string, number>;
	lastStop?: AssistantMessage["stopReason"];
}

interface Recap {
	title: string;
	tone: "neutral" | "warning" | "error";
	stats: string;
	draft: string;
}

function oneLine(text: string): string {
	return text.replace(/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/g, " ").replace(/\s+/g, " ").trim();
}

function readPlan(phases: readonly TodoPhase[]): Plan | undefined {
	const multiPhase = phases.length > 1;
	const steps: Step[] = [];
	let completed = 0;
	let dropped = 0;
	let active: Step | undefined;
	let pending: Step | undefined;
	for (const phase of phases) {
		const label = multiPhase ? oneLine(phase.name) : "";
		for (const task of phase.tasks) {
			const content = oneLine(task.content);
			const step = { text: label ? `${label} · ${content}` : content, status: task.status };
			steps.push(step);
			switch (step.status) {
				case "completed":
					completed++;
					break;
				case "abandoned":
					dropped++;
					break;
				case "in_progress":
					active ??= step;
					break;
				case "pending":
					pending ??= step;
					break;
			}
		}
	}
	return steps.length ? { steps, completed, dropped, next: active ?? pending } : undefined;
}

function progress(plan: Plan): string {
	return `${plan.completed}/${plan.steps.length} steps done${plan.dropped ? ` · ${plan.dropped} dropped` : ""}`;
}

function summarize(run: Run, stop: Run["lastStop"]): Recap | undefined {
	const { plan, tools, failures, failedTools } = run;
	const alert = stop === "error" || stop === "aborted" || stop === "length";
	// Plain replies already have a result in the transcript. Don't add an empty card for them.
	if (!alert && !plan && tools === 0) return;

	const stats: string[] = [];
	if (plan) stats.push(progress(plan));
	if (tools > 0) {
		const names: string[] = [];
		for (const [name, count] of failedTools) {
			if (names.length === 3) break;
			names.push(`${oneLine(name)}${count > 1 ? ` ×${count}` : ""}`);
		}
		const more = failedTools.size - names.length;
		if (more > 0) names.push(`+${more} more`);
		stats.push(`${tools} tool result${tools === 1 ? "" : "s"}${failures ? ` · ${failures} failed (${names.join(", ")})` : ""}`);
	}

	const title = stop === "error" ? "Turn failed" : stop === "aborted" ? "Turn interrupted"
		: stop === "length" ? "Reply cut off" : "Turn recap";
	const tone = stop === "error" ? "error" : alert || failures > 0 ? "warning" : "neutral";
	const draft = stop === "error"
		? "Help me recover from the last turn’s error. Explain what went wrong and what I can try next."
		: stop === "aborted" || stop === "length"
			? "Pick up from where the last turn left off. Check what already finished before continuing."
			: plan?.next
				? "Review what is still open in the plan and continue with the next unfinished step."
				: failures > 0
					? "Review the failed tool results from the last turn. Did any leave work incomplete?"
					: "Review what you just did and call out anything I should verify.";
	return { title, tone, stats: stats.join(" · "), draft };
}

function planView(model: Signal<Plan | undefined>) {
	const expanded = signal(false);
	const page = signal(0);
	const pages = computed(() => Math.ceil((model()?.steps.length ?? 0) / stepsPerPage));
	const shownPage = computed(() => Math.max(0, Math.min(page(), pages() - 1)));
	return jsx("col", {
		role: "claude.plan",
		motionKey: "live-plan",
		gap: "xs",
		children: [
			jsx("row", {
				role: "claude.plan.header",
				gap: "sm",
				align: "center",
				children: [
					jsx("button", {
						role: "claude.plan.toggle",
						variant: "quiet",
						size: "sm",
						text: () => {
							const plan = model();
							return plan ? `Plan · ${progress(plan)}` : "Plan";
						},
						title: () => expanded() ? "Collapse plan steps" : "Expand plan steps",
						on: expanded,
						onAction: (action: string) => {
							if (action !== "click") return;
							if (!expanded.peek()) {
								const plan = model.peek();
								page.set(plan?.next ? Math.floor(plan.steps.indexOf(plan.next) / stepsPerPage) : 0);
							}
							expanded.set(!expanded.peek());
						},
					}, "toggle"),
					() => {
						if (expanded()) return;
						const next = model()?.next;
						if (!next) return;
						const text = `${next.status === "in_progress" ? "In progress" : "Next"} · ${next.text}`;
						return jsx("text", { role: "claude.plan.current", text, title: text, lines: 1, truncate: "end", shrink: 1 }, "current");
					},
				],
			}, "header"),
			() => {
				const plan = expanded() ? model() : undefined;
				if (!plan) return;
				const current = shownPage();
				const start = current * stepsPerPage;
				const children = plan.steps.slice(start, start + stepsPerPage).map(({ text, status }, i) => {
					const { label, mark, tone } = statuses[status];
					return jsx("text", {
						role: "claude.plan.step",
						text: `${mark}  ${text}`,
						tone,
						title: `${label}: ${text}`,
						aria: `${label}: ${text}`,
						lines: 1,
						truncate: "end",
					}, String(start + i));
				});
				if (pages() > 1) {
					children.push(jsx("row", {
						gap: "xs",
						align: "center",
						children: [
							pageButton("Previous", current === 0, () => page.set(current - 1)),
							jsx("text", { text: `${current + 1}/${pages()}`, tone: "muted" }, "count"),
							pageButton("Next", current + 1 >= pages(), () => page.set(current + 1)),
						],
					}, "pager"));
				}
				return jsx("col", { role: "claude.plan.steps", gap: "xs", children }, "steps");
			},
		],
	});
}

function pageButton(text: string, disabled: boolean, pick: () => void) {
	return jsx("button", {
		role: "claude.plan.page", text, variant: "quiet", size: "sm", disabled,
		onAction: (action: string) => { if (action === "click" && !disabled) pick(); },
	}, text);
}

function recapView(recap: Recap, insert: () => boolean, dismiss: () => void) {
	const open = signal(false);
	const draftExists = signal(false);
	return jsx("col", {
		role: "claude.recap",
		motionKey: "turn-recap",
		gap: "xs",
		children: [
			jsx("row", {
				role: "claude.recap.header",
				gap: "sm",
				align: "center",
				wrap: true,
				children: [
					jsx("text", { role: "claude.recap.title", text: recap.title, tone: recap.tone }, "title"),
					recap.stats ? jsx("text", { role: "claude.recap.stats", text: recap.stats, tone: "muted" }, "stats") : undefined,
					jsx("button", {
						role: "claude.recap.followup", variant: "quiet", size: "sm", on: open,
						text: () => open() ? "Hide follow-up" : "Follow-up…",
						onAction: (action: string) => { if (action === "click") open.set(!open.peek()); },
					}, "followup"),
					jsx("button", {
						role: "claude.recap.dismiss", text: "Dismiss", variant: "quiet", size: "sm",
						onAction: (action: string) => { if (action === "click") dismiss(); },
					}, "dismiss"),
				],
			}, "header"),
			() => open() ? jsx("row", {
				align: "center", gap: "sm", wrap: true,
				children: [
					jsx("text", { role: "claude.recap.draft", text: recap.draft, wrap: "word", shrink: 1 }, "draft"),
					jsx("button", {
						role: "claude.recap.insert", text: "Insert draft", variant: "quiet", size: "sm",
						onAction: (action: string) => { if (action === "click" && !insert()) draftExists.set(true); },
					}, "insert"),
					() => draftExists() ? jsx("text", {
						role: "claude.recap.hint", text: "Your draft is unchanged. The composer must be empty to insert this suggestion.",
						tone: "muted", wrap: "word",
					}, "hint") : undefined,
				],
			}, "suggestion") : undefined,
		],
	});
}

const extension: ExtensionFactory = pi => {
	const livePlan = signal<Plan | undefined>(undefined);
	let sessionId: string | undefined;
	let showingMain = true;
	let run: Run | undefined;
	let recap: Recap | undefined;
	let shown: "plan" | "recap" | undefined;
	let mount = 0;

	function publish(ctx: ExtensionContext) {
		const visible = showingMain && nativeRendering();
		const plan = visible ? run?.plan : undefined;
		const result = visible ? recap : undefined;
		const next = plan ? "plan" : result ? "recap" : undefined;
		livePlan.set(plan);
		if (next === shown) return;
		shown = next;
		const version = ++mount;
		const id = sessionId;
		if (!next) {
			ctx.ui.setWidget(widget, undefined);
			return;
		}
		ctx.ui.setWidget(widget, () => {
			if (!nativeRendering()) return;
			const transition = (view: ReturnType<typeof planView>) => jsx("col", {
				role: "claude.progress", transition: "layout", transitionMs: 200, children: view,
			});
			if (plan) return transition(planView(livePlan));
			if (!result) return;
			const isCurrent = () => version === mount && ctx.sessionManager.getSessionId() === id;
			const dismiss = () => {
				if (!isCurrent()) return;
				recap = undefined;
				publish(ctx);
			};
			return transition(recapView(result, () => {
				if (!isCurrent() || ctx.ui.getEditorText() !== "") return false;
				// setEditorText is a replacement API, including for rich draft atoms. Only fill an empty composer.
				ctx.ui.setEditorText(result.draft);
				dismiss();
				return true;
			}, dismiss));
		}, { placement: "aboveEditor" });
	}

	function reset(ctx: ExtensionContext) {
		if (ctx.mode !== "tui" || ctx.agent.kind !== "main") return;
		sessionId = ctx.sessionManager.getSessionId();
		run = undefined;
		recap = undefined;
		publish(ctx);
	}

	function isSession(ctx: ExtensionContext): boolean {
		return ctx.mode === "tui" && ctx.agent.kind === "main" && ctx.sessionManager.getSessionId() === sessionId;
	}

	// /todo edits and eval/provider bridges can commit without a `todo` result
	// message. At turn boundaries inspect only the branch entries added since
	// the previous check, keeping the latest canonical snapshot in branch order.
	function refreshExternalPlan(ctx: ExtensionContext, active: Run): boolean {
		const manager = ctx.sessionManager;
		let entry = manager.getLeafEntry();
		const tip = entry?.id ?? null;
		const previous = active.todoLeaf;
		active.todoLeaf = tip;
		while (entry && entry.id !== previous) {
			if (entry.type === "custom" && entry.customType === pi.pi.USER_TODO_EDIT_CUSTOM_TYPE) {
				active.plan = readPlan(pi.pi.getLatestTodoPhasesFromEntries([entry]));
				return true;
			}
			if (entry.type === "message") {
				const message = entry.message;
				if (message.role === "toolResult" && message.toolName === "todo" && pi.pi.committedTodoPhases({
					content: message.content, details: message.details, isError: message.isError,
				})) break; // The newest snapshot was already applied by message_end.
			}
			entry = entry.parentId === null ? undefined : manager.getEntry(entry.parentId);
		}
		return false;
	}

	pi.on("session_start", (_event, ctx) => reset(ctx));
	pi.on("session_switch", (_event, ctx) => {
		showingMain = true;
		reset(ctx);
	});
	pi.on("session_clear", (_event, ctx) => reset(ctx));
	pi.on("session_tree", (_event, ctx) => reset(ctx));
	pi.on("session_branch", (_event, ctx) => reset(ctx));
	pi.on("session_shutdown", (_event, ctx) => reset(ctx));
	pi.on("agent_view_changed", ({ agentId }, ctx) => {
		if (!isSession(ctx)) return;
		showingMain = agentId === undefined;
		publish(ctx);
	});

	pi.on("agent_start", (_event, ctx) => {
		if (!isSession(ctx) || !nativeRendering() || run) return;
		const manager = ctx.sessionManager;
		const phases = pi.pi.getLatestTodoPhasesFromEntries(manager.getBranch());
		const plan = phases.some(phase => phase.tasks.some(task => task.status === "in_progress" || task.status === "pending"))
			? readPlan(phases) : undefined;
		run = {
			startedAt: Date.now(), todoLeaf: manager.getLeafId(), plan,
			tools: 0, failures: 0, failedTools: new Map(),
		};
		recap = undefined;
		publish(ctx);
	});

	pi.on("turn_end", (_event, ctx) => {
		if (run && isSession(ctx) && refreshExternalPlan(ctx, run)) publish(ctx);
	});

	pi.on("message_end", ({ message }, ctx) => {
		if (!run || !isSession(ctx)) return;
		if (message.role === "assistant") {
			run.lastStop = message.stopReason;
			return;
		}
		if (message.role !== "toolResult") return;
		run.tools++;
		if (message.isError) {
			run.failures++;
			run.failedTools.set(message.toolName, (run.failedTools.get(message.toolName) ?? 0) + 1);
			return;
		}
		if (message.toolName !== "todo") return;
		// The built-in `todo` tool returns the whole canonical list in its result. Don't predict
		// status from tool inputs, or reapply a failed, refused, or read-only operation.
		const phases = pi.pi.committedTodoPhases({
			content: message.content, details: message.details, isError: message.isError,
		});
		if (!phases) return;
		run.plan = readPlan(phases);
		publish(ctx);
	});

	pi.on("agent_end", (event, ctx) => {
		if (!run || !isSession(ctx) || event.willContinue) return;
		refreshExternalPlan(ctx, run);
		// Extensions receive a session-wide message array here, so result totals come from
		// message_end during this run, not by counting the prior transcript again.
		const latest = run.lastStop === undefined ? event.messages.findLast(message => message.role === "assistant") : undefined;
		const stop = run.lastStop ?? (latest?.role === "assistant" && latest.timestamp >= run.startedAt ? latest.stopReason : undefined);
		recap = summarize(run, stop);
		run = undefined;
		publish(ctx);
	});
};

export default extension;
