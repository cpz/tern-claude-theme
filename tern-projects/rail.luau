local chat = require("./chat")
local chapters = require("./chapters")
local sessions = require("./sessions")
local ui = tern.ui
local panels = {}
local labels = {
	environment = "Environment", context = "Context", changes = "Changes", outputs = "Outputs",
	tasks = "Background tasks", servers = "Local previews", connectors = "Connectors",
}
local order = { "environment", "context", "changes", "outputs", "tasks", "servers", "connectors" }
local hidden = tern.kv.get("rail.hidden") or {}
local reduced = tern.kv.get("motion.reduced") == true
local prefix = "Claude session details · "

local function motion()
	-- Tern currently parses prefers-reduced-motion but never matches it.
	tern.css("claude-motion", if reduced then [[
		:root { --claude-still: 0s; --claude-pause: paused; --claude-effect: none; }
	]] else "")
end
motion()

local function button(text, act, icon, title)
	return ui.button(text, { variant = "quiet", size = "sm", icon = icon, title = title, actions = { click = act } })
end

local function detail(text)
	return ui.node("text", { text = text, title = text, wrap = "none", truncate = "middle", tone = "muted" })
end

local function valid(cx, state)
	return panels[state.pane] == state and cx.session:tab_of(state.pane) == state.tab
		and cx.session:tab_of(state.source) == state.tab
end

local function short(n)
	return if n >= 1000 then string.format("%.1fk", n / 1000) else tostring(n)
end

local function summary(status)
	local added, removed, paths, files = 0, 0, {}, {}
	for _, group in { "conflicts", "staged", "unstaged" } do
		for _, change in status[group] do
			if not paths[change.path] then
				paths[change.path] = true
				table.insert(files, change.path)
			end
			local stat = change[group .. "_stat"]
			if stat then added += stat[1]; removed += stat[2] end
		end
	end
	return { files = files, added = added, removed = removed, conflicts = #status.conflicts }
end

local function draw(state, cx)
	if not valid(cx, state) then return end
	local pane = cx.session:pane(state.source)
	local dock = chat.dock(cx, state.source)
	local data = dock and dock.data or {}
	local agent
	for _, entry in cx.agents:list() do
		if entry.pane == state.source then agent = entry; break end
	end
	local nodes = { ui.node("row", { key = "title", role = "claude.rail.heading", align = "center" }, {
		ui.node("text", { text = "Session", grow = 1 }),
		button("×", "rail.close", nil, "Hide session rail"),
	}), ui.node("row", { key = "actions", role = "claude.rail.toolbar", gap = "xs" }, {
		button(chat.mode(cx), "rail.view", "list", "Transcript view"),
		button("Chapters", "rail.chapters", "pin"),
		button("…", "rail.options", nil, "Session options"),
	}) }
	local function card(id, body)
		if hidden[id] then return end
		table.insert(nodes, ui.node("section", {
			key = id, role = "claude.rail." .. id, head = labels[id], motionKey = id,
			collapsible = true, gap = "xs", actions = { menu = { { id = "rail.hide." .. id, label = "Hide " .. labels[id] } } },
		}, body))
	end
	local env = { detail(if pane.cwd ~= "" then pane.cwd else pane.title) }
	if state.repo then
		local repo = state.repo
		local branch = repo.branch or (repo.head and repo.head:sub(1, 8)) or "Detached HEAD"
		if repo.ahead > 0 or repo.behind > 0 then branch ..= string.format("  ↑%d ↓%d", repo.ahead, repo.behind) end
		table.insert(env, button(branch, "rail.git", "branch", "Open Git"))
	end
	if state.instructions then table.insert(env, button("Project instructions", "rail.instructions", "file")) end
	if agent then table.insert(env, detail((data.model or (type(agent.model) == "string" and agent.model) or "Agent") .. " · " .. agent.state)) end
	card("environment", env)
	local context = {}
	if data.tokens and data.limit and data.limit > 0 then
		local value = data.tokens / data.limit
		table.insert(context, ui.node("meter", { value = value, label = string.format("%.0f%%", 100 * value), thresholds = { warn = 0.75, bad = 0.9 } }))
		table.insert(context, detail(short(data.tokens) .. " / " .. short(data.limit) .. " tokens"))
	elseif dock and dock.meter and type(dock.meter.value) == "number" then
		table.insert(context, ui.meter(dock.meter.value, string.format("%.0f%%", dock.meter.value * 100)))
	elseif data.limit then table.insert(context, detail(short(data.limit) .. " token window")) end
	if #context > 0 then card("context", context) end
	local changes = state.changes
	if changes then
		local count = #changes.files
		local body = {}
		if count > 0 then
			table.insert(body, ui.text({ ui.span(tostring(count) .. (if count == 1 then " file   " else " files   ")),
				ui.span("+" .. changes.added, "success"), ui.span("  −" .. changes.removed, "error") }))
			if changes.conflicts > 0 then table.insert(body, ui.text(ui.span(changes.conflicts .. " conflicts", "warning"))) end
			for i = 1, math.min(4, count) do
				local file = changes.files[i]
				table.insert(body, ui.node("text", {
					key = "file." .. tern.sha256(file), role = "claude.rail.changed",
					text = file, title = file, wrap = "none", truncate = "middle", tone = "muted",
				}))
			end
			table.insert(body, button("Review changes", "rail.review", "diff"))
		else table.insert(body, detail("Working tree clean")) end
		table.insert(body, button(state.pr or "Check PR and CI", "rail.pr", nil, "Look up this branch with GitHub CLI"))
		card("changes", body)
	elseif state.gitError then card("changes", { detail(state.gitError) }) end
	if data.outputs and #data.outputs > 0 then
		local outputs = {}
		for i, path in data.outputs do table.insert(outputs, button(path, "rail.output." .. i, "file", path)) end
		card("outputs", outputs)
	end
	local tasks, previews = {}, {}
	if dock then
		for i, task in dock.tasks do
			if i > 10 then break end
			table.insert(tasks, button(task.aria or (task.ref .. " · " .. task.status), "rail.task." .. i))
		end
	end
	for _, item in cx.session:panes() do
		if item.tab ~= state.tab or item.pane == state.source then continue end
		if item.kind == "terminal" and item.busy then
			table.insert(tasks, button(item.title, "rail.focus." .. item.pane, "terminal"))
		elseif item.kind == "browser" and item.url then
			local origin = item.url:match("^(https?://localhost:%d+)") or item.url:match("^(https?://127%.0%.0%.1:%d+)") or item.url:match("^(https?://%[::1%]:%d+)")
			if origin then table.insert(previews, button(origin, "rail.focus." .. item.pane, "globe")) end
		end
	end
	if #tasks > 0 then card("tasks", tasks) end
	if #previews > 0 then card("servers", previews) end
	if data.connectors and #data.connectors > 0 then
		local connectors = {}
		for _, name in data.connectors do table.insert(connectors, detail(name)) end
		card("connectors", connectors)
	end
	local tools = { button("Sessions", "rail.sessions"), button("Cards", "rail.cards"), button("Refresh", "rail.refresh") }
	if dock and dock.queue then table.insert(nodes, button("Edit queued messages", "rail.queue")) end
	if dock then table.insert(nodes, ui.row({ button("Side chat", "rail.side"), button("Quote", "rail.quote") })) end
	table.insert(nodes, ui.node("row", { key = "controls", role = "claude.rail.toolbar", gap = "xs" }, tools))
	local view = ui.node("col", { role = "claude.rail", gap = "sm", transition = "layout", transitionMs = if reduced then 0 else 200 }, nodes)
	local encoded = tern.json.encode(view)
	if state.last ~= encoded then
		cx.canvas:set(state.pane, { view = view })
		state.last = encoded
	end
end

local function refresh(state, cx)
	if not valid(cx, state) then return end
	local pane = cx.session:pane(state.source)
	if pane.cwd ~= state.cwd then
		state.cwd, state.repo, state.changes, state.pr, state.gitError = pane.cwd, nil, nil, nil, nil
	end
	draw(state, cx)
	if cx.hosts:current().kind ~= "local" or pane.cwd == "" then return end
	local ticket = {}
	state.ticket = ticket
	cx.git:repo(state.source):next(function(repo, _, owner)
		if not valid(owner, state) or state.ticket ~= ticket then return end
		if not repo or not state.repo or state.repo.head ~= repo.head or state.repo.branch ~= repo.branch then state.pr = nil end
		state.repo = repo
		local path = (if repo then repo.root else state.cwd) .. "/AGENTS.md"
		state.instructions = if tern.fs.exists(path) then path else nil
		if not repo or hidden.changes then
			state.changes = nil
			draw(state, owner)
			return
		end
		owner.git:status(repo):next(function(status, _, window)
			if not valid(window, state) or state.ticket ~= ticket then return end
			state.changes = if status then summary(status) else nil
			state.gitError = if status then nil else "Could not read Git status"
			draw(state, window)
		end)
	end)
end

local function pullRequest(state, cx)
	local repo = state.repo
	if not repo or state.pr == "Checking…" then return end
	local ok, pending = pcall(tern.process.run, { "gh", "pr", "view", "--json", "number,state,statusCheckRollup" },
		{ cwd = repo.root, timeout_ms = 10000, env = { GH_PROMPT_DISABLED = "1" } })
	if not ok then cx:toast("error", "GitHub CLI not found"); return end
	state.pr = "Checking…"
	draw(state, cx)
	pending:next(function(result, _, owner)
		if not valid(owner, state) or not state.repo or state.repo.head ~= repo.head or state.repo.branch ~= repo.branch then return end
		state.pr = nil
		if result and result.status == 0 then
			local pr = tern.json.decode(result.stdout)
			local checks, passed, failed = pr.statusCheckRollup, 0, 0
			if type(checks) ~= "table" then checks = {} end
			for _, check in checks do
				local status = check.conclusion or check.state
				if status == "SUCCESS" or status == "NEUTRAL" or status == "SKIPPED" then passed += 1
				elseif check.status == "COMPLETED" or status == "FAILURE" or status == "ERROR" then failed += 1 end
			end
			state.pr = string.format("#%d · %s · %s", pr.number, pr.state, if failed > 0 then failed .. " failed" elseif #checks == 0 then "No checks" else passed .. "/" .. #checks .. " passed")
		else owner:toast("info", "PR unavailable", "Check the branch and GitHub CLI sign-in.") end
		draw(state, owner)
	end)
end

local function miniature(cx, pane)
	local target = cx.session:pane(pane)
	if not target or not target.tab then return end
	local ok, err
	if target.floating then ok, err = cx.layout:dock(pane)
	else ok, err = cx.layout:float(pane, nil, "br", { focus = false, size = { 0.35, 0.32 } }) end
	if not ok then cx:toast("info", "Preview needs another pane", err) end
end

local function redraw(cx)
	for _, state in panels do draw(state, cx) end
end
chat.onModeChanged = redraw

local function toggleMotion(cx)
	reduced = not reduced
	tern.kv.set("motion.reduced", reduced)
	motion()
	redraw(cx)
	cx:toast("info", if reduced then "Reduced motion" else "Full motion")
end

local function visibility(cx, key)
	hidden[key] = if hidden[key] then nil else true
	tern.kv.set("rail.hidden", hidden)
	for _, state in panels do refresh(state, cx) end
end

local function options(state, cx, cards)
	local items = {}
	if cards then
		for _, id in order do table.insert(items, { id = id, label = labels[id], current = not hidden[id] }) end
	else
		items = {
			{ label = "Transcript view…", id = "view" },
			{ label = "Show or hide cards…", id = "cards" },
			{ label = "Reduce motion", current = reduced, id = "motion" },
		}
		for _, pane in cx.session:panes() do
			if pane.tab == state.tab and pane.pane ~= state.pane and pane.pane ~= state.source then
				table.insert(items, { label = (if pane.floating then "Restore " else "Minimize ") .. pane.title, pane = pane.pane })
			end
		end
	end
	cx:pick({ items = items, placeholder = if cards then "Toggle a card · empty cards hide automatically" else "Session options" }):next(function(item, _, owner)
		if not item or not valid(owner, state) then return end
		if cards then visibility(owner, item.id)
		elseif item.id == "view" then chat.choose(owner)
		elseif item.id == "motion" then toggleMotion(owner)
		elseif item.id == "cards" then options(state, owner, true)
		elseif item.pane and owner.session:tab_of(item.pane) == state.tab then miniature(owner, item.pane) end
	end)
end

tern.on("canvas_action", function(ev, cx)
	local state = panels[ev.pane]
	if not state or not valid(cx, state) then return false end
	local act, key = ev.act:match("^rail%.(%a+)%.?(.*)$")
	local source = state.source
	if act == "close" then cx.layout:close(state.pane)
	elseif act == "view" then chat.choose(cx)
	elseif act == "chapters" then chapters.open(cx, source)
	elseif act == "sessions" then sessions.open(cx)
	elseif act == "refresh" then refresh(state, cx)
	elseif act == "options" or act == "cards" then options(state, cx, act == "cards")
	elseif act == "hide" and labels[key] then visibility(cx, key)
	elseif act == "pr" then pullRequest(state, cx)
	elseif act == "instructions" and state.instructions then cx:open(state.instructions, "tab")
	elseif act == "review" then cx.layout:focus(source); cx:command("review_changes")
	elseif act == "git" and state.repo then cx.git:open(state.repo, { how = "tab" })
	elseif act == "side" or act == "quote" then chat.draft(cx, source, act == "side")
	elseif act == "focus" and tonumber(key) and cx.session:tab_of(tonumber(key)) == state.tab then cx.layout:focus(tonumber(key))
	elseif act == "task" or act == "queue" or act == "output" then
		local dock = chat.dock(cx, source)
		if not dock then return true end
		local task = dock.tasks[tonumber(key)]
		local file = dock.data and dock.data.outputs and dock.data.outputs[tonumber(key)]
		if act == "task" and task and dock.tray then
			cx.layout:focus(source)
			cx.session:event(source, { ev = "action", sf = dock.surface, id = dock.tray, act = if task.item == "done" then "tray.peek" else "tray.open", value = task.ref })
		elseif act == "queue" and dock.queue then
			cx.layout:focus(source)
			cx.session:event(source, { ev = "action", sf = dock.surface, id = dock.queue, act = "queue.edit" })
		elseif act == "output" and file then cx:open(state.cwd .. "/" .. file, "tab") end
	else return false end
	return true
end)

local function attach(cx, pane, source)
	local state = { pane = pane, source = source, tab = cx.session:tab_of(source) }
	panels[pane] = state
	refresh(state, cx)
end

local function discover(cx)
	for _, canvas in cx.canvas:list() do
		if canvas.owner ~= tern.plugin.id or not canvas.about or canvas.about:sub(1, #prefix) ~= prefix then continue end
		local source = tonumber(canvas.about:sub(#prefix + 1))
		if source and not panels[canvas.pane] and cx.session:tab_of(source) and cx.session:tab_of(source) == cx.session:tab_of(canvas.pane) then
			attach(cx, canvas.pane, source)
		end
	end
end

local function toggle(cx)
	local source = cx.session:focused()
	if not source then return end
	discover(cx)
	local tab = cx.session:tab_of(source)
	for _, state in panels do
		if state.tab == tab and valid(cx, state) then cx.layout:close(state.pane); return end
	end
	local pane, err = cx.canvas:open({ title = "Session", about = prefix .. source, view = ui.text("Session details"),
		target = source, dir = "right", ratio = 0.28, focus = false })
	if not pane then cx:toast("error", "Cannot open session details", err); return end
	attach(cx, pane, source)
end

tern.timer(0, discover)
tern.on("pane_closed", function(ev, cx)
	panels[ev.pane] = nil
	for id, state in panels do
		if state.source == ev.pane then
			panels[id] = nil
			if cx.session:pane(id) and cx.session:tab_of(id) == state.tab then cx.layout:close(id) end
		end
	end
end)
for _, event in { "agent_finished", "cwd", "command_finished" } do
	tern.on(event, function(ev, cx)
		for _, state in panels do
			if ev.pane == state.source or state.tab == cx.session:tab_of(ev.pane) then refresh(state, cx) end
		end
	end)
end
tern.on("focus", function(ev, cx)
	for _, state in panels do if ev.tab == state.tab then draw(state, cx) end end
end)
tern.on("agent_state", function(ev, cx)
	for _, state in panels do
		if ev.pane ~= state.source then continue end
		draw(state, cx)
		if ev.new == "working" and not state.live then
			local function update(owner)
				state.live = nil
				if not valid(owner, state) then return end
				for _, agent in owner.agents:list() do
					if agent.pane == state.source and agent.state == "working" then
						if owner.session:tab_of(owner.session:focused()) == state.tab then draw(state, owner) end
						state.live = tern.timer(1200, update)
						break
					end
				end
			end
			state.live = tern.timer(1200, update)
		end
	end
end)

tern.command({ id = "session-rail", title = "Show/hide session rail", icon = "dock-right", run = toggle })
tern.command({ id = "motion", title = "Toggle reduced motion", run = toggleMotion })
tern.command({ id = "mini-preview", title = "Minimize or restore pane", run = function(cx) miniature(cx, cx.session:focused()) end })
return { toggle = toggle }
