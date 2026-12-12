local chat = {}

-- Ask only for the dock. A long transcript can exhaust the surface node cap
-- before the editor, tray or context gauge is reached.
function chat.dock(cx, pane)
	local tree = cx.session:surface(pane, { root = "dock", nodes = 600, max_chars = 64000 })
	if not tree or not tree.surface or tree.surface.role ~= "omp.session" then return nil end
	local info = { tasks = {}, surface = tree.surface.id }
	local function visit(node, composer)
		local p = node.p or {}
		composer = composer or p.role == "omp.composer.line"
		if p.role == "claude.session.data" and type(p.text) == "string" then
			local ok, data = pcall(tern.json.decode, p.text)
			if ok and type(data) == "table" then info.data = data end
		elseif p.role == "omp.composer.context" then info.meter = p
		elseif p.role == "omp.tray" then info.tray = node.id
		elseif p.role == "omp.tray.card" then table.insert(info.tasks, p)
		elseif p.role == "omp.queue" then info.queue = node.id
		elseif p.ask or p.stay then info.busy = true
		elseif composer and node.k == "editor" and not p.hidden then info.editor = node end
		for _, child in node.c or {} do visit(child, composer) end
	end
	-- An explicit root always comes back in main, even for the dock.
	if tree.main then visit(tree.main, false) end
	return info
end

local modes = {
	{ label = "Normal", detail = "Fold tools and thinking", work = true, thinking = true },
	{ label = "Thinking", detail = "Show available thinking, fold tools", work = true, thinking = false },
	{ label = "Verbose", detail = "Show every step", work = false, thinking = false },
}

function chat.mode(cx)
	local work, thinking = cx.settings:get("surface_fold_work"), cx.settings:get("surface_fold_thinking")
	for i, m in modes do
		if m.work == work and m.thinking == thinking then return m.label, i end
	end
	return "Custom", 0
end

local function apply(cx, mode)
	cx.settings:set_many({ surface_fold_work = mode.work, surface_fold_thinking = mode.thinking })
	if chat.onModeChanged then tern.timer(0, chat.onModeChanged) end
	cx:toast("info", "Transcript · " .. mode.label, "Applies to all Tern chats")
end

function chat.choose(cx)
	local _, index = chat.mode(cx)
	for i, m in modes do m.current = i == index end
	cx:pick({ items = modes, placeholder = "Transcript view · all chats" }):next(function(mode, _, owner)
		if mode then apply(owner, mode) end
	end)
end

-- Use one length-checked TSP edit. Never type untrusted text into a shell or
-- simulate Return, and keep a draft (including its opaque attachment markers).
local function utf16(text)
	local count = 0
	for _, cp in utf8.codes(text) do count += if cp > 65535 then 2 else 1 end
	return count
end

function chat.draft(cx, pane, side)
	local selection = cx.session:selection(pane, { max_chars = 12000 })
	if selection and selection.chars_clipped then
		cx:toast("info", "Select a shorter excerpt", "Up to 12,000 characters")
		return
	end
	local dock = chat.dock(cx, pane)
	local field = dock and dock.editor
	if not field or dock.busy or type(field.p.text) ~= "string" or field.more then
		cx:toast("info", "Open the main omp composer first")
		return
	end
	local text = field.p.text
	if side and text ~= "" then
		cx:toast("info", "Your draft is still here", "Clear it before starting a side question.")
		return
	end
	if not side and not selection then
		cx:toast("info", "Select a passage in the chat first")
		return
	end
	local add = if side then "/btw " elseif text ~= "" then "\n\n" else ""
	if selection then add ..= "> " .. selection.text:gsub("\r?\n", "\n> ") .. "\n\n" end
	local at = utf16(text)
	cx.layout:focus(pane)
	cx.session:event(pane, {
		ev = "edit", sf = dock.surface, id = field.id,
		from = at, to = at, text = add, cursor = at + utf16(add), len = at,
	})
end

tern.command({ id = "side-chat", title = "Ask in side chat", icon = "message",
	run = function(cx) chat.draft(cx, cx.session:focused(), true) end })
tern.command({ id = "quote", title = "Attach selection as context", icon = "selection",
	run = function(cx)
		local pane = cx.session:pane("@focused")
		if pane and (pane.kind == "git" or pane.kind == "file") then cx:command("send_selection_to_agent")
		elseif pane then chat.draft(cx, pane.pane, false) end
	end })
tern.command({ id = "transcript", title = "Transcript view…", icon = "list", run = chat.choose })
tern.command({ id = "cycle-view", title = "Cycle transcript view", keys = { "ctrl+alt+o" },
	available = function(cx)
		local pane = cx.session:focused()
		if not pane then return false end
		local t = cx.session:surface(pane, { nodes = 1 })
		return t ~= nil and t.surface ~= nil and t.surface.role == "omp.session"
	end,
	run = function(cx)
		local _, index = chat.mode(cx)
		apply(cx, modes[index % #modes + 1])
	end })

return chat
