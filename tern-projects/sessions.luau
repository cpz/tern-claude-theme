local filters = {
	{ label = "All projects and chats", icon = "sidebar" },
	{ label = "Projects only", icon = "folder", kind = "project" },
	{ label = "Chats only", icon = "message", kind = "chat" },
	{ label = "Pinned", icon = "pin", pinned = true },
	{ label = "Unread", icon = "bell", unread = true },
	{ label = "Needs input", icon = "prompt", state = "waiting_input" },
	{ label = "Working", icon = "activity", state = "working" },
	{ label = "Idle", icon = "pause", state = "idle" },
	{ label = "Exited", icon = "stop", state = "exited" },
}
local actions = {
	{ label = "Pin a project or chat…", icon = "pin", pinned = false, set_pin = true, verb = "pin" },
	{ label = "Unpin a project or chat…", icon = "pin", pinned = true, set_pin = false, verb = "unpin" },
	{ label = "Mark a chat as read…", icon = "check", kind = "chat", unread = true, set_unread = false, verb = "mark read" },
	{ label = "Mark a chat as unread…", icon = "bell", kind = "chat", unread = false, set_unread = true, verb = "mark unread" },
}
local states = {
	waiting_input = { label = "Needs input", icon = "prompt" },
	working = { label = "Working", icon = "activity" },
	idle = { label = "Idle", icon = "message" },
	exited = { label = "Exited", icon = "stop" },
}
local state_order = { "waiting_input", "working", "idle", "exited" }

-- Native ids are exact Lua numbers, scoped to this window. Persist pin
-- membership separately from the transient read state and the live catalogue.
local function entry_key(kind, id)
	return kind .. ":" .. string.format("%.0f", id)
end

local function pins_key(cx)
	return "session-switcher.pins." .. cx:window_key()
end

local function forget_pin(cx, key)
	local store = pins_key(cx)
	local pins = tern.kv.get(store)
	if not pins or pins[key] == nil then return end
	pins[key] = nil
	tern.kv.set(store, if next(pins) then pins else nil)
end

local unread_override = {}

local function mark_activity(pane, cx)
	if pane ~= cx.session:focused() then unread_override[pane] = true end
end

tern.on("agent_state", function(ev, cx)
	if ev.new == "waiting_input" then mark_activity(ev.pane, cx) end
end)

tern.on("agent_finished", function(ev, cx)
	if ev.result == "done" or ev.result == "failed" then
		mark_activity(ev.pane, cx)
	elseif ev.result == "closed" then
		unread_override[ev.pane] = nil
	end
end)

tern.on("focus", function(ev)
	unread_override[ev.pane] = nil
end)

tern.on("pane_closed", function(ev, cx)
	unread_override[ev.pane] = nil
	forget_pin(cx, entry_key("chat", ev.pane))
end)

tern.on("session_ended", function(ev, cx)
	forget_pin(cx, entry_key("project", ev.session))
end)

local function name(value)
	local text = value and value:gsub("%c", " "):match("^%s*(.-)%s*$")
	return if text == "" then nil else text
end

local function catalog(cx)
	local pins = tern.kv.get(pins_key(cx)) or {}
	local hosts, projects, by_session, by_key = {}, {}, {}, {}
	for _, host in cx.hosts:list() do hosts[host.id] = host end
	for _, session in cx.sessions:list() do
		local key = entry_key("project", session.id)
		local host = hosts[session.host]
		local host_key = if not host then tostring(session.host)
			elseif host.kind == "local" then "local" else "remote:" .. (host.address or host.name)
		local label = name(session.name) or "Unnamed project"
		if host and host.kind == "remote" then label ..= " @ " .. host.name end
		local project = {
			kind = "project", key = key, label = label, id = session.id, host = host_key,
			current = session.current, pinned = pins[key] == host_key,
			tabs = session.tabs, chats = {}, counts = {}, unread_count = 0,
		}
		table.insert(projects, project)
		by_session[session.id], by_key[key] = project, project
	end

	local agents = cx.agents:list()
	if #agents == 0 then return projects, by_key end

	local tabs = {}
	for _, tab in cx.session:tabs() do tabs[tab.id] = tab end
	local focused = cx.session:focused()
	for _, agent in agents do
		local pane = cx.session:pane(agent.pane)
		-- Parked chats have no parent tab and aren't part of the switcher.
		local tab = pane and pane.tab and tabs[pane.tab]
		local project = tab and by_session[tab.session]
		if not project then continue end

		local key = entry_key("chat", agent.pane)
		local tab_name = name(tab.name)
		local title = name(pane.title) or tab_name or name(pane.program) or "Agent chat"
		if tab_name and tab_name ~= title then title = tab_name .. " · " .. title end
		local current = focused == agent.pane
		local unread = unread_override[agent.pane]
		if unread == nil then unread = not current and pane.alert == true end
		local chat = {
			kind = "chat", key = key, label = title .. " — " .. project.label,
			id = project.id, pane = agent.pane, host = project.host,
			current = current, pinned = pins[key] == project.host,
			state = agent.state, unread = unread, position = tab.position, cwd = agent.cwd,
		}
		project.counts[agent.state] = (project.counts[agent.state] or 0) + 1
		if unread then project.unread_count += 1 end
		table.insert(project.chats, chat)
		by_key[key] = chat
	end
	return projects, by_key
end

local function matches(entry, view)
	if view.kind and entry.kind ~= view.kind then return false end
	if view.pinned ~= nil and entry.pinned ~= view.pinned then return false end
	local unread = if entry.pane then entry.unread else entry.unread_count > 0
	if view.unread ~= nil and unread ~= view.unread then return false end
	if not view.state then return true end
	return if entry.pane then entry.state == view.state else entry.counts[view.state] ~= nil
end

local function item(entry, group)
	local detail = {}
	if entry.pinned then table.insert(detail, "Pinned") end
	local icon = "folder"
	if entry.pane then
		local state = states[entry.state]
		icon = state.icon
		table.insert(detail, state.label)
		table.insert(detail, if entry.unread then "Unread" else "Read")
		table.insert(detail, "Tab " .. entry.position)
		if entry.cwd ~= "" then table.insert(detail, entry.cwd) end
	else
		if entry.unread_count > 0 then table.insert(detail, entry.unread_count .. " unread") end
		for _, state in state_order do
			local count = entry.counts[state]
			if count then table.insert(detail, count .. " " .. states[state].label:lower()) end
		end
		table.insert(detail, entry.tabs .. (if entry.tabs == 1 then " tab" else " tabs"))
	end
	return {
		label = entry.label, group = if entry.pinned then "Pinned" else group,
		detail = table.concat(detail, " · "), icon = if entry.pinned then "pin" else icon,
		current = entry.current, key = entry.key, host = entry.host,
	}
end

local show_options
local function show_entries(cx, view, back_to)
	local projects = catalog(cx)
	local control = if back_to then { label = "Back to filters and actions", icon = "back" }
		else { label = "Filters and session actions…", icon = "sliders" }
	local items, others = { control }, {}
	local function add(entry, group)
		if matches(entry, view) then
			table.insert(if entry.pinned then items else others, item(entry, group))
		end
	end
	for _, project in projects do add(project, "Projects") end
	for _, project in projects do
		for _, chat in project.chats do add(chat, "Chats · " .. project.label) end
	end
	for _, row in others do table.insert(items, row) end
	if #items == 1 then control.detail = "No matching projects or chats" end

	cx:pick({
		items = items, icon = view.icon, action = view.verb or "open",
		placeholder = if view == filters[1] then "Switch project or chat…" else view.label,
	}):next(function(choice, _err, fresh)
		if not choice or not fresh then return end
		if not choice.key then
			show_options(fresh, back_to or view)
			return
		end

		-- The project may have closed, or the chat moved, while the picker was up.
		local _, entries = catalog(fresh)
		local entry = entries[choice.key]
		if not entry or entry.host ~= choice.host then
			fresh:toast("info", "That project or chat is no longer available")
			show_entries(fresh, view, back_to)
			return
		end

		if view.set_pin ~= nil then
			if view.set_pin then
				local store = pins_key(fresh)
				local pins = tern.kv.get(store) or {}
				pins[entry.key] = entry.host
				tern.kv.set(store, pins)
			else
				forget_pin(fresh, entry.key)
			end
			fresh:toast("success", if view.set_pin then "Pinned" else "Unpinned", entry.label)
		elseif view.set_unread ~= nil then
			unread_override[entry.pane] = view.set_unread
			fresh:toast("success", if view.set_unread then "Marked as unread" else "Marked as read", entry.label)
		else
			if fresh.sessions:current().id ~= entry.id then fresh.sessions:switch(entry.id) end
			if entry.pane then
				fresh.layout:focus(entry.pane)
				unread_override[entry.pane] = nil
			end
			return
		end
		show_entries(fresh, back_to)
	end)
end

show_options = function(cx, filter)
	local items = { { label = "Back to sessions", icon = "back" } }
	for _, view in filters do
		table.insert(items, { label = view.label, icon = view.icon, group = "Filter", current = view == filter, view = view })
	end
	for _, view in actions do
		table.insert(items, { label = view.label, icon = view.icon, group = "Actions", view = view })
	end
	cx:pick({ items = items, icon = "sliders", placeholder = "Filters and session actions" }):next(function(choice, _err, fresh)
		if not choice or not fresh then return end
		local view = choice.view or filter
		show_entries(fresh, view, if view.verb then filter else nil)
	end)
end

local function open(cx)
	show_entries(cx, filters[1])
end

tern.command({ id = "sessions", title = "Switch project or chat…", icon = "sidebar", run = open })

return { open = open }
