local windows = tern.runtime.os == "windows"
local home = tern.getenv(if windows then "USERPROFILE" else "HOME")

-- A window-side tern.fs call would block the UI on a slow or disconnected drive.
-- Start in the requested directory and return NUL-delimited paths (including on Windows).
local list_folders = if windows then {
	"powershell.exe", "-NoProfile", "-NonInteractive", "-Command", [[
		$ErrorActionPreference = 'Stop'
		[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
		Set-Location -LiteralPath $env:TERN_PROJECT_FOLDER
		$here = (Get-Location).ProviderPath
		$parent = [IO.Directory]::GetParent($here)
		[Console]::Write($here + [char]0 + $parent.FullName + [char]0)
		foreach ($dir in [IO.Directory]::EnumerateDirectories($here)) {
			[Console]::Write([IO.Path]::GetFileName($dir) + [char]0)
		}
	]],
} else {
	"/bin/sh", "-c", [[
		here=$(pwd -P) || exit 1
		parent=${here%/*}
		[ -n "$parent" ] || [ "$here" = / ] || parent=/
		printf '%s\000%s\000' "$here" "$parent"
		for dir in ./* ./.[!.]* ./..?*; do
			if [ -d "$dir" ]; then printf '%s\000' "${dir#./}"; fi
		done
	]],
}

local function join(dir, name)
	local last = dir:sub(-1)
	return dir .. (if last == "/" or (windows and last == "\\") then "" else "/") .. name
end

local function resolve_path(base, path)
	if path == "~" then
		return home
	end
	if path:sub(1, 2) == "~/" or (windows and path:sub(1, 2) == "~\\") then
		return home and join(home, path:sub(3))
	end
	if path:sub(1, 1) == "/" or (windows and (path:sub(1, 2) == "\\\\" or path:match("^%a:[/\\]"))) then
		return path
	end
	return base and join(base, path)
end

local active
local browse

local function is_current(request, cx)
	if not cx or request ~= active then return false end
	if cx.hosts:current().id == request.host then return true end
	active = nil
	cx:toast("info", "Project not created", "The active host changed.")
	return false
end

local function ask_path(request, cx, base, value)
	cx:prompt({
		placeholder = "Project folder path",
		value = value,
		icon = "folder",
		action = "open folder",
	}):next(function(path, _, next_cx)
		if not path or not is_current(request, next_cx) then return end
		local dir = path ~= "" and resolve_path(base, path)
		if not dir then
			next_cx:toast("error", "Enter a folder path")
			ask_path(request, next_cx, base, path)
			return
		end
		browse(request, next_cx, dir, base, path)
	end)
end

browse = function(request, cx, dir, base, typed)
	local function failed(next_cx)
		next_cx:toast("error", "Couldn't open folder", dir)
		ask_path(request, next_cx, base, typed or dir)
	end
	local options = { timeout_ms = 5000 }
	if windows then
		options.env = { TERN_PROJECT_FOLDER = dir }
	else
		options.cwd = dir
	end
	local started, operation = pcall(tern.process.run, list_folders, options)
	if not started then
		failed(cx)
		return
	end
	operation:next(function(result, _, next_cx)
		if not is_current(request, next_cx) then return end
		local here, parent, rest = nil, nil, nil
		if result and result.status == 0 then
			here, parent, rest = result.stdout:match("^([^%z]+)%z([^%z]*)%z()")
		end
		if not here then
			failed(next_cx)
			return
		end
		local children = {}
		for child in result.stdout:sub(rest):gmatch("([^%z]+)%z") do
			table.insert(children, child)
		end
		table.sort(children)
		local items = {
			{ label = "Create project here", detail = here, icon = "folder-plus", create = true },
			{ label = "Enter folder path…", icon = "folder-go", enter = true },
		}
		if parent ~= "" then
			table.insert(items, { label = "Parent folder", detail = parent, icon = "arrow-up", dir = parent })
		end
		for _, child in children do
			table.insert(items, { label = child, icon = "folder", dir = join(here, child), group = "Folders" })
		end
		-- The path in the first row can be truncated before the final component.
		local folder = here:match(if windows then "[^/\\]+$" else "[^/]+$") or here
		local hint = "Project folder · " .. folder
		next_cx:pick({ placeholder = hint, icon = "folder", action = "select", items = items })
			:next(function(item, _, choice_cx)
				if not item or not is_current(request, choice_cx) then return end
				if item.create then
					active = nil
					if choice_cx.session:find_session(request.name) then
						choice_cx:toast("error", "A project with that name already exists", request.name)
					else
						choice_cx.sessions:create({ name = request.name, cwd = here })
					end
				elseif item.enter then
					ask_path(request, choice_cx, here, here)
				else
					browse(request, choice_cx, item.dir, here)
				end
			end)
	end)
end

local function ask_name(request, cx, dir, value)
	cx:prompt({
		placeholder = "Project name",
		icon = "folder-plus",
		value = value,
		action = "choose folder",
	}):next(function(value, _, next_cx)
		if not value or not is_current(request, next_cx) then return end
		local name = value:match("^%s*(.-)%s*$")
		if name == "" or next_cx.session:find_session(name) then
			next_cx:toast("error", if name == "" then "Enter a project name" else "A project with that name already exists")
			ask_name(request, next_cx, dir, value)
			return
		end
		request.name = name
		if dir then
			browse(request, next_cx, dir)
		else
			ask_path(request, next_cx)
		end
	end)
end

tern.command({
	id = "new",
	title = "New project…",
	icon = "folder-plus",
	run = function(cx)
		local host = cx.hosts:current()
		if host.kind ~= "local" then
			cx:toast("info", "Project folder browsing is local only", "Use New session on a remote host.")
			return
		end
		local pane = cx.session:pane("@focused")
		local cwd = pane and pane.cwd
		local request = { host = host.id }
		active = request
		ask_name(request, cx, if cwd and cwd ~= "" then cwd else home)
	end,
})

tern.chrome.widget("new", {
	name = "New project",
	description = "Name a project and choose the folder for its first tab.",
	icon = "plus",
	render = function()
		return {
			text = "New project",
			title = "New project (Tern session)",
			command = "plugin.claude-projects.new",
		}
	end,
})
