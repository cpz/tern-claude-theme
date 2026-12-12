local ui = tern.ui
local store_key = "chapters.v1"
local preview_prefix = "claude-chapters-preview:v1/"
local identity_role = "claude.chapters.identity"
local max_title = 120
local max_excerpt = 16 * 1024
local max_saved_text = 384 * 1024
local max_chapters = 160
local max_per_session = 60
local page_size = 48
local max_messages = 1000

local function clip(text, bytes)
	if #text <= bytes then return text, false end
	local boundary = utf8.offset(text, 0, bytes + 1)
	return text:sub(1, boundary - 1), true
end

local function one_line(text, bytes)
	local start = text:find("[^%s%c]")
	if not start then return "" end
	local head, clipped = clip(text:sub(start, start + bytes + 3), bytes)
	local label = head:gsub("[%s%c]+", " "):gsub(" +$", "")
	return if clipped then label .. "…" else label
end

local function dock_identity(node)
	if not node then return nil end
	local props = node.p
	if props and props.role == identity_role and type(props.title) == "string" and props.title ~= "" then
		return props.title
	end
	for _, child in node.c or {} do
		local id = dock_identity(child)
		if id then return id end
	end
	return nil
end

local function session_key(cx, pane)
	if not pane or not cx.session:pane(pane) then return nil end
	local tree = cx.session:surface(pane, { root = "dock", nodes = 512 })
	if type(tree) ~= "table" or tree.surface.role ~= "omp.session" then return nil end
	-- A Tern pane or wire surface may be reused by /new, /resume, and /fork.
	-- The omp extension publishes the durable session id, not its mutable name.
	local id = dock_identity(tree.main)
	return if id then tern.sha256(id) else nil
end

local function require_session(cx, pane, key)
	if session_key(cx, pane) == key then return true end
	cx:toast("info", "The source conversation changed", "Open Chapters again from the omp chat.")
	return false
end

local function source_scope(cx, pane)
	local key = session_key(cx, pane)
	if key then return { key = key, source = pane } end
	cx:toast("info", "Chapters need a native omp conversation", "Open the main chat in Tern with the Claude theme's omp extension loaded.")
	return nil
end

local function read_store()
	return tern.kv.get(store_key) or { next_id = 1, chapters = {} }
end

local function find_chapter(store, scope, id)
	for index, chapter in store.chapters do
		if chapter.session == scope.key and chapter.id == id then return chapter, index end
	end
	return nil
end

local function save_title(cx, value)
	local title = value:gsub("[%s%c]+", " "):match("^ *(.-) *$")
	if title == "" or #title > max_title then
		cx:toast("info", "Chapter title not saved", "Use a non-blank title of at most 120 UTF-8 bytes.")
		return nil
	end
	return title
end

local function kind_label(kind)
	if kind == "user" then return "You" end
	if kind == "assistant" then return "Assistant" end
	return "Selection"
end

local function choose_title(cx, value, action, callback)
	cx:prompt({ value = value, placeholder = "Chapter title", icon = "pin", action = action })
		:next(function(answer, _, fresh)
			if not answer or not fresh then return end
			local title = save_title(fresh, answer)
			if title then callback(fresh, title) end
		end)
end

local function save_pin(cx, scope, kind, text, clipped)
	local excerpt, shortened = clip(text, max_excerpt)
	clipped = clipped or shortened
	if clipped then
		cx:toast("info", "This pin will save an excerpt", "Only the first 16 KiB will be kept. Select a smaller passage to pin a different part.")
	end
	local label = one_line(excerpt, 84)
	choose_title(cx, if label == "" then kind_label(kind) else label, "save pin", function(fresh, title)
		if not require_session(fresh, scope.source, scope.key) then return end
		local store = read_store()
		local count, bytes = 0, #title + #excerpt
		for _, chapter in store.chapters do
			if chapter.session == scope.key then count += 1 end
			bytes += #chapter.title + #chapter.excerpt
		end
		if count >= max_per_session then
			fresh:toast("info", "This conversation has 60 chapters", "Remove a pin before adding another.")
			return
		end
		if #store.chapters >= max_chapters or bytes > max_saved_text then
			fresh:toast("info", "Chapter storage is full", "Remove a pin before adding another. Existing pins were kept.")
			return
		end
		table.insert(store.chapters, {
			id = tostring(store.next_id),
			session = scope.key,
			kind = kind,
			title = title,
			excerpt = excerpt,
			clipped = clipped == true,
		})
		store.next_id += 1
		tern.kv.set(store_key, store)
		fresh:toast("success", "Chapter pinned", title)
	end)
end

local function pick_pin(cx, scope)
	-- Selection is read for this pane only, before a picker can clear it.
	local selection = cx.session:selection(scope.source, { max_chars = max_excerpt + 1 })
	if selection and not selection.text:find("%S") then selection = nil end

	local function pick_page(fresh, offset)
		if not require_session(fresh, scope.source, scope.key) then return end
		local last = math.min(offset + page_size + 1, max_messages)
		local messages = fresh.agents:transcript(scope.source, { last = last }) or {}
		local items, texts = {}, {}
		if selection then
			table.insert(items, {
				label = "Selected text · " .. one_line(selection.text, 90),
				icon = "pin",
				action = "selection",
			})
		end
		if offset > 0 then
			table.insert(items, { label = "Newer messages…", icon = "arrow-up", action = "newer" })
		end
		if #messages > offset + page_size then
			table.insert(items, { label = "Older messages…", icon = "arrow-down", action = "older" })
		end
		for index = #messages - offset, math.max(1, #messages - offset - page_size + 1), -1 do
			local message = messages[index]
			-- Ignore tools and chrome. Tern's structured transcript omits thinking.
			if (message.role == "user" or message.role == "assistant") and type(message.text) == "string" then
				local label = one_line(message.text, 112)
				if label ~= "" then
					texts[index] = message.text
					table.insert(items, {
						label = kind_label(message.role) .. " · " .. label,
						detail = string.format("%d from latest", #messages - index + 1),
						group = "Transcript",
						index = index,
						kind = message.role,
					})
				end
			end
		end
		if #items == 0 then
			fresh:toast("info", "No messages to pin yet", "Send a message or select text in the omp chat.")
			return
		end
		fresh:pick({ items = items, placeholder = "Choose text to pin…", icon = "pin", action = "continue" })
			:next(function(item, _, next_cx)
				if not item or not next_cx or not require_session(next_cx, scope.source, scope.key) then return end
				if item.action == "newer" then
					pick_page(next_cx, offset - page_size)
				elseif item.action == "older" then
					pick_page(next_cx, offset + page_size)
				elseif item.action == "selection" then
					save_pin(next_cx, scope, "selection", selection.text, selection.chars_clipped)
				else
					save_pin(next_cx, scope, item.kind, texts[item.index], false)
				end
			end)
	end

	pick_page(cx, 0)
end

local function preview_scope(canvas)
	if not canvas or canvas.owner ~= tern.plugin.id or canvas.about:sub(1, #preview_prefix) ~= preview_prefix then return nil end
	local key, source, id = canvas.about:sub(#preview_prefix + 1):match("^([a-f0-9]+)/(%d+)/(%d+)$")
	if not key then return nil end
	return { key = key, source = tonumber(source) }, id
end

local function chapter_neighbors(store, scope, index)
	local previous, following
	for i = index - 1, 1, -1 do
		local chapter = store.chapters[i]
		if chapter.session == scope.key then previous = chapter break end
	end
	for i = index + 1, #store.chapters do
		local chapter = store.chapters[i]
		if chapter.session == scope.key then following = chapter break end
	end
	return previous, following
end

local function show_preview(cx, scope, chapter, previous, following, pane)
	local meta = kind_label(chapter.kind) .. " · Read-only pin" .. (if chapter.clipped then " · First 16 KiB only" else "")
	local view = ui.node("col", { key = "chapter-preview", role = "claude.chapters.preview", gap = "sm" }, {
		ui.node("text", { role = "claude.chapters.heading", spans = { ui.span(chapter.title, "strong") } }),
		ui.node("text", { role = "claude.chapters.meta", spans = { ui.span(meta, "muted") } }),
		ui.rule(),
		ui.node("text", { role = "claude.chapters.body", text = chapter.excerpt }),
	})
	local function button(text, icon, action, disabled)
		return ui.button(text, {
			key = action, icon = icon, disabled = disabled, variant = "quiet", size = "sm",
			actions = { click = preview_prefix .. action },
		})
	end
	local dock = ui.node("row", { key = "chapter-tools", role = "claude.chapters.toolbar", gap = "sm", wrap = true }, {
		button("Outline", "list", "outline"),
		button("Previous", "arrow-left", "previous", previous == nil),
		button("Next", "arrow-right", "next", following == nil),
		button("Copy", "copy", "copy"),
		button("Manage", "gear", "manage"),
	})
	local spec = {
		title = "Chapter preview",
		about = preview_prefix .. scope.key .. "/" .. string.format("%.0f", scope.source) .. "/" .. chapter.id,
		view = view,
		dock = dock,
	}
	if not pane then
		for _, canvas in cx.canvas:list() do
			local saved = preview_scope(canvas)
			if saved and saved.key == scope.key then pane = canvas.pane break end
		end
	end
	if pane then
		cx.canvas:set(pane, spec)
		if cx.session:focused() ~= pane then cx.layout:focus(pane) end
	else
		local opened, err = cx.canvas:open({ title = spec.title, about = spec.about, view = view, dock = dock, how = "tab" })
		if not opened then cx:toast("error", "Couldn't open the chapter preview", err) end
	end
end

local function copy_pin(cx, chapter)
	cx:copy(chapter.excerpt)
	cx:toast("success", if chapter.clipped then "Pinned excerpt copied" else "Chapter copied")
end

local function show_outline(cx, scope, pane)
	local store = read_store()
	local items = {}
	for i = #store.chapters, 1, -1 do
		local chapter = store.chapters[i]
		if chapter.session == scope.key then
			table.insert(items, {
				label = chapter.title,
				detail = kind_label(chapter.kind) .. (if chapter.clipped then " · Excerpt" else ""),
				id = chapter.id,
			})
		end
	end
	if not pane or session_key(cx, scope.source) == scope.key then
		table.insert(items, { label = "Pin a chapter…", icon = "plus" })
	end
	if #items == 0 then
		cx:toast("info", "No chapters in this conversation")
		return
	end
	local placeholder = if #items == 1 and not items[1].id then "No chapters yet" else "Search chapter titles…"
	cx:pick({ items = items, placeholder = placeholder, icon = "pin", action = "open" })
		:next(function(item, _, fresh)
			if not item or not fresh then return end
			if not pane and not require_session(fresh, scope.source, scope.key) then return end
			if not item.id then
				pick_pin(fresh, scope)
				return
			end
			local saved = read_store()
			local chapter, index = find_chapter(saved, scope, item.id)
			if not chapter then
				fresh:toast("info", "That chapter was removed")
				return
			end
			local previous, following = chapter_neighbors(saved, scope, index)
			local viewer = if pane and preview_scope(fresh.canvas:get(pane)) then pane else nil
			show_preview(fresh, scope, chapter, previous, following, viewer)
		end)
end

local function preview_action(cx, pane, action)
	local scope, id = preview_scope(cx.canvas:get(pane))
	if not scope then return false end
	if action == "outline" then
		show_outline(cx, scope, pane)
		return true
	end
	local store = read_store()
	local chapter, index = find_chapter(store, scope, id)
	if not chapter then
		cx:toast("info", "That chapter was removed")
		return true
	end
	local previous, following = chapter_neighbors(store, scope, index)
	if action == "copy" then
		copy_pin(cx, chapter)
	elseif action == "previous" or action == "next" then
		local target = if action == "previous" then previous else following
		if target then
			local _, next_index = find_chapter(store, scope, target.id)
			local before, after = chapter_neighbors(store, scope, next_index)
			show_preview(cx, scope, target, before, after, pane)
		end
	elseif action == "manage" then
		local items = {
			{ label = "Back to chapter outline", icon = "list", action = "outline" },
			{ label = "Copy pinned text", icon = "copy", action = "copy" },
			{ label = "Rename chapter…", action = "rename" },
			{ label = "Remove chapter…", action = "remove" },
		}
		if previous then table.insert(items, { label = "Previous · " .. previous.title, icon = "arrow-left", action = "previous" }) end
		if following then table.insert(items, { label = "Next · " .. following.title, icon = "arrow-right", action = "next" }) end
		cx:pick({ items = items, placeholder = "Chapter actions…", icon = "pin" }):next(function(item, _, fresh)
			if not item or not fresh then return end
			local current, current_id = preview_scope(fresh.canvas:get(pane))
			if not current or current.key ~= scope.key or current_id ~= id then return end
			if item.action == "rename" then
				choose_title(fresh, chapter.title, "rename", function(after, title)
					local saved = read_store()
					local pin, at = find_chapter(saved, scope, id)
					if not pin then
						after:toast("info", "That chapter was removed")
						return
					end
					-- Reserve title space in the cap so renames never need to evict a pin.
					local bytes = #title - #pin.title
					for _, entry in saved.chapters do bytes += #entry.title + #entry.excerpt end
					if bytes > max_saved_text then
						after:toast("info", "Chapter storage is full", "Use a shorter title or remove a pin.")
						return
					end
					pin.title = title
					tern.kv.set(store_key, saved)
					local shown, shown_id = preview_scope(after.canvas:get(pane))
					if shown and shown.key == scope.key and shown_id == id then
						local before, following_pin = chapter_neighbors(saved, scope, at)
						show_preview(after, scope, pin, before, following_pin, pane)
					end
				end)
			elseif item.action == "remove" then
				fresh:pick({
					placeholder = "Remove this chapter pin?", action = "confirm", icon = "pin",
					items = {
						{ label = "Keep chapter" },
						{ label = "Remove chapter", detail = chapter.title, remove = true },
					},
				}):next(function(answer, _, after)
					if not answer or not answer.remove or not after then return end
					local saved = read_store()
					local pin, at = find_chapter(saved, scope, id)
					if not pin then return end
					table.remove(saved.chapters, at)
					tern.kv.set(store_key, saved)
					for _, canvas in after.canvas:list() do
						local shown, shown_id = preview_scope(canvas)
						if shown and shown.key == scope.key and shown_id == id then after.layout:close(canvas.pane) end
					end
					after:toast("success", "Chapter removed", pin.title)
				end)
			else
				preview_action(fresh, pane, item.action)
			end
		end)
	else
		return false
	end
	return true
end

local function open(cx, source_pane)
	local pane = source_pane or cx.session:focused()
	if not source_pane and pane and preview_scope(cx.canvas:get(pane)) then
		preview_action(cx, pane, "manage")
		return
	end
	local scope = source_scope(cx, pane)
	if scope then show_outline(cx, scope) end
end

tern.on("canvas_action", function(ev, cx)
	if ev.owner ~= tern.plugin.id or ev.act:sub(1, #preview_prefix) ~= preview_prefix then return false end
	return preview_action(cx, ev.pane, ev.act:sub(#preview_prefix + 1))
end)

tern.command({ id = "chapters", title = "Session chapters…", icon = "pin", run = open })
tern.command({
	id = "pin-chapter",
	title = "Pin chapter…",
	icon = "pin",
	run = function(cx)
		local scope = source_scope(cx, cx.session:focused())
		if scope then pick_pin(cx, scope) end
	end,
})

return { open = open }
