local ui = tern.ui
local windows = tern.runtime.os == "windows"
local home = tern.getenv(if windows then "USERPROFILE" else "HOME")
local fields = { name = "layer.form.name.input", folder = "layer.form.folder.input" }

-- Run directory reads off the plugin worker, including on slow drives.
-- NUL delimiters keep spaces, brackets and Unicode literal.
local folder_worker = if windows then {
	"powershell.exe", "-NoProfile", "-NonInteractive", "-Command", [[
		$ErrorActionPreference = 'Stop'
		[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
		Set-Location -LiteralPath $env:TERN_PROJECT_FOLDER
		$here = (Get-Location).ProviderPath
		[Console]::Write($here + [char]0)
		if ($env:TERN_PROJECT_LIST -eq 'yes') {
			[Console]::Write([IO.Directory]::GetParent($here).FullName + [char]0)
			foreach ($dir in [IO.Directory]::EnumerateDirectories($here)) {
				[Console]::Write([IO.Path]::GetFileName($dir) + [char]0)
			}
		}
	]],
} else {
	"/bin/sh", "-c", [[
		here=$(pwd -P) || exit 1
		printf '%s\000' "$here"
		if [ "$TERN_PROJECT_LIST" = yes ]; then
			parent=${here%/*}
			[ -n "$parent" ] || [ "$here" = / ] || parent=/
			printf '%s\000' "$parent"
			for dir in ./* ./.[!.]* ./..?*; do
				if [ -d "$dir" ]; then printf '%s\000' "${dir#./}"; fi
			done
		fi
	]],
}

local function join(dir, name)
	local last = dir:sub(-1)
	return dir .. (if last == "/" or (windows and last == "\\") then "" elseif windows then "\\" else "/") .. name
end

local function resolve_path(base, path)
	if path == "" then return nil end
	if path == "~" then return home end
	if path:sub(1, 2) == "~/" or (windows and path:sub(1, 2) == "~\\") then
		return home and join(home, path:sub(3))
	end
	if path:sub(1, 1) == "/" or (windows and (path:sub(1, 2) == "\\\\" or path:match("^%a:[/\\]"))) then
		return path
	end
	return base and join(base, path)
end

-- Surface input offsets are UTF-16. Keep them through selections, paste and IME.
local function units(cp)
	return if cp > 0xFFFF then 2 else 1
end

local function length(text)
	local count = 0
	for _, cp in utf8.codes(text) do count += units(cp) end
	return count
end

local function byte_at(text, cursor)
	for byte, cp in utf8.codes(text) do
		if cursor < units(cp) then return byte end
		cursor -= units(cp)
	end
	return #text + 1
end

local function splice(field, from, to, text)
	text = text:gsub("[%z\r\n]", "")
	field.text = field.text:sub(1, byte_at(field.text, from) - 1) .. text .. field.text:sub(byte_at(field.text, to))
	field.cursor = from + length(text)
	field.anchor = nil
end

local function focus(state, field, cx)
	state.focus = field
	cx:frame({ { "focus", fields[field] } })
end

local function suggest_name(state, path)
	if state.custom_name then return end
	local leaf = path and path:match(if windows then "([^/\\]+)[/\\]*$" else "([^/]+)/*$") or ""
	local text = if leaf == "." or leaf == ".." then "" else leaf:gsub("[%z\r\n]", " ")
	local name = state.name
	if name.text ~= text then
		name.text, name.cursor, name.anchor, name.error = text, length(text), nil, nil
	end
end

local function changed(state, field)
	state[field].error = nil
	if field == "folder" or state.work == "create" then state.work = nil end
	if field == "folder" then
		state.entries, state.selected = nil, nil
		suggest_name(state, resolve_path(state.base, state.folder.text))
	else
		state.custom_name = state.name.text:find("%S") ~= nil
	end
end

local function directory(state, kind, cx)
	local path = resolve_path(state.base, state.folder.text)
	if not path then
		state.folder.error = "Enter a folder path."
		focus(state, "folder", cx)
		return
	end
	local options = { timeout_ms = 5000, env = { TERN_PROJECT_LIST = if kind == "browse" then "yes" else "no" } }
	if windows then options.env.TERN_PROJECT_FOLDER = path else options.cwd = path end
	local started, operation = pcall(tern.process.run, folder_worker, options)
	if not started then
		state.folder.error = "Couldn't open this folder."
		return
	end
	state.work, state.selected, state.folder.error = kind, nil, nil
	local ticket = {}
	state.ticket = ticket
	if kind == "browse" then state.entries = nil end
	operation:next(function(result)
		if state.closed or state.work ~= kind or state.ticket ~= ticket then return end
		state.work = nil
		local here, rest
		if result and result.status == 0 then here, rest = result.stdout:match("^([^%z]+)%z()") end
		if here then suggest_name(state, here) end
		if not here then
			state.folder.error = "Couldn't open this folder."
		elseif kind == "create" then
			local name = state.name.text:match("^%s*(.-)%s*$")
			if name == "" then
				state.name.error = "Enter a project name."
				focus(state, "name", cx)
			else
				local data = tern.base64.encode(tern.json.encode({ name = name, folder = here }), { url = true })
				cx:open("claude-project-form:" .. data, { window = state.window })
			end
		else
			local parent, start = result.stdout:match("([^%z]*)%z()", rest)
			local entries = {}
			for child in result.stdout:sub(start):gmatch("([^%z]+)%z") do table.insert(entries, child) end
			table.sort(entries)
			state.entries = {}
			if parent ~= "" then table.insert(state.entries, { label = "Parent folder", path = parent, icon = "arrow-up" }) end
			for _, child in entries do
				table.insert(state.entries, { label = child, path = join(here, child), icon = "folder" })
			end
		end
		cx:render()
	end)
end

local function open_entry(state, index, cx)
	local entry = state.entries and state.entries[index]
	if not entry then return end
	state.folder.text, state.folder.cursor, state.folder.anchor = entry.path, length(entry.path), nil
	suggest_name(state, entry.path)
	focus(state, "folder", cx)
	directory(state, "browse", cx)
end

local function close(state, cx)
	state.closed = true
	cx:exit()
end

local function field(state, key, label, props)
	local value = state[key]
	props.key, props.aria, props.text = "input", label, value.text
	props.cursor, props.anchor = value.cursor, value.anchor
	return ui.node("field", { key = key, label = label, error = value.error }, { ui.node("input", props) })
end

tern.block.define("form", {
	font = "sans",
	features = { "edit" },
	init = function(cx, args)
		local cwd = if args[2] and args[2] ~= "" then args[2] else home
		local state = {
			window = args[1], base = cwd, focus = "name",
			name = { text = "", cursor = 0 },
			folder = { text = cwd or "", cursor = length(cwd or "") },
		}
		tern.sleep(0):next(function() if not state.closed then focus(state, "name", cx) end end)
		return state
	end,
	view = function(state)
		local body = {
			field(state, "name", "Project name", { placeholder = "Defaults to the folder name" }),
			field(state, "folder", "Project folder", {
				placeholder = "Enter a local folder path", icon = "folder",
				buttons = { { act = "browse", text = "Browse…", icon = "folder-open", disabled = state.work ~= nil } },
			}),
		}
		if state.work == "browse" then
			table.insert(body, ui.text("Reading folders…"))
		elseif state.entries then
			local list = ui.list(state.entries)
			list.p = { key = "folders", max = { lines = 6 }, empty = "No subfolders" }
			for i, item in list.c do item.p.key = tostring(i - 1) end
			if state.selected then list.p.selected = "layer.form.folders." .. (state.selected - 1) end
			table.insert(body, list)
		end
		table.insert(body, ui.node("row", { key = "actions", justify = "end", gap = "sm" }, {
			ui.button("Cancel", { actions = { click = "cancel" } }),
			ui.button("Create project", { variant = "primary", busy = state.work == "create", disabled = state.work ~= nil, actions = { click = "create" } }),
		}))
		return { layer = ui.col({ ui.node("overlay", {
			key = "form", role = "claude.project-form", head = "New project", size = "md", modal = true,
			foot = "layer.form.actions", actions = { outside = "cancel" },
		}, body) }) }
	end,
	key = function(state, key, cx)
		local k = key.name
		if k == "escape" then close(state, cx); return end
		if k == "tab" then focus(state, if state.focus == "name" then "folder" else "name", cx); return end
		if k == "enter" then
			if not state.work then
				if state.focus == "folder" and state.selected then
					open_entry(state, state.selected, cx)
				else
					directory(state, "create", cx)
				end
			end
			return
		end
		if state.focus == "folder" and (k == "up" or k == "down") then
			if state.work then return false end
			if not state.entries then
				directory(state, "browse", cx)
			elseif #state.entries > 0 then
				state.selected = math.clamp((state.selected or 0) + (if k == "down" then 1 else -1), 1, #state.entries)
			end
			return
		end
		local value = state[state.focus]
		local cursor = value.cursor
		local first, last = math.min(cursor, value.anchor or cursor), math.max(cursor, value.anchor or cursor)
		if (key.ctrl or key.meta) and k == "a" then value.anchor, value.cursor = 0, length(value.text); return end
		if (key.ctrl or key.meta or key.alt) and not key.text then return false end
		local byte = byte_at(value.text, cursor)
		local prev = cursor - (if byte > 1 then units(utf8.codepoint(value.text, utf8.offset(value.text, -1, byte))) else 0)
		local next_ = cursor + (if byte <= #value.text then units(utf8.codepoint(value.text, byte)) else 0)
		if k == "left" or k == "right" or k == "home" or k == "end" then
			value.anchor = if key.shift then (value.anchor or cursor) else nil
			value.cursor = if k == "home" then 0 elseif k == "end" then length(value.text)
				elseif k == "left" then (if key.shift or first == last then prev else first)
				else (if key.shift or first == last then next_ else last)
			return
		end
		if k == "backspace" or k == "delete" then
			if first == last then first, last = if k == "backspace" then prev else cursor, if k == "delete" then next_ else cursor end
			splice(value, first, last, "")
		elseif key.text then
			splice(value, first, last, key.text)
		else
			return false
		end
		changed(state, state.focus)
	end,
	event = function(state, ev, cx)
		if ev.ev == "action" then
			if ev.act == "cancel" then close(state, cx)
			elseif ev.act == "name-conflict" then
				state.name.error = "A project with that name already exists."
				focus(state, "name", cx)
			elseif ev.act == "browse" and not state.work then
				if state.entries then state.entries, state.selected = nil, nil
				else focus(state, "folder", cx); directory(state, "browse", cx) end
			elseif ev.act == "create" and not state.work then directory(state, "create", cx) end
		elseif ev.ev == "select" and ev.id == "layer.form.folders" and not state.work then
			local index = tonumber(ev.item:match("%.(%d+)$"))
			if index then open_entry(state, index + 1, cx) end
		else
			for key, id in fields do
				if ev.id ~= id then continue end
				if ev.ev == "focus" then focus(state, key, cx)
				elseif ev.ev == "edit" and ev.len == length(state[key].text) then
					splice(state[key], ev.from, ev.to, ev.text)
					changed(state, key)
				end
				break
			end
		end
	end,
})
