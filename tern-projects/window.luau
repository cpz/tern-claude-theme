local form_pane
local scheme = "claude-project-form:"

local project_id
local project_motion
local alternate_motion = false

-- window_start does not run again on Reload settings.
tern.timer(0, function(cx)
	local project = cx and cx.sessions:current()
	if project and not project_id then project_id = project.id end
end)

tern.on("focus", function(_, cx)
	local project = cx.sessions:current()
	if not project or project.id == project_id then return end
	local previous = project_id
	project_id = project.id
	if not previous then return end

	local direction = "next"
	for _, entry in cx.sessions:list() do
		if entry.id == previous then break end
		if entry.id == project.id then
			direction = "prev"
			break
		end
	end

	-- Custom tones are CSS attributes. Reuse this per-window widget rather
	-- than attaching a sheet to other windows or replaying motion on tab focus.
	alternate_motion = not alternate_motion
	project_motion = "claude-" .. direction .. (if alternate_motion then "-a" else "-b")
	tern.chrome.refresh()
end)

-- Only the currently open form can submit. Other links using this private
-- scheme are swallowed rather than handed to the system.
tern.route.link(function(link, cx)
	if link.url:sub(1, #scheme) ~= scheme then return nil end
	if form_pane and link.pane == form_pane and cx.session:focused() == form_pane then
		local data = tern.json.decode(tern.base64.decode(link.url:sub(#scheme + 1)))
		if cx.session:find_session(data.name) then
			cx.session:event(form_pane, { ev = "action", id = "layer.form", act = "name-conflict" })
		else
			local pane = form_pane
			form_pane = nil
			cx.layout:close(pane)
			cx.sessions:create({ name = data.name, cwd = data.folder })
		end
	end
	return { handled = true }
end)

tern.on("pane_closed", function(ev)
	if ev.pane == form_pane then form_pane = nil end
end)

tern.on("unload", function(cx)
	if form_pane and cx.session:pane(form_pane) then cx.layout:close(form_pane) end
end)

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
		if form_pane and cx.session:pane(form_pane) then
			cx.layout:focus(form_pane)
			return
		end
		local pane = cx.session:pane("@focused")
		form_pane = cx:new_block("claude-projects.form", { cx:window_key(), pane and pane.cwd or "" }, "over")
		if not form_pane then cx:toast("error", "Couldn't open the project form", "Reload Tern settings and try again.") end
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
			tone = project_motion,
			command = "plugin.claude-projects.new",
		}
	end,
})
