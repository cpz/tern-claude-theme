tern.chrome.widget("new", {
	name = "New project",
	description = "Create a Tern session with its own tabs.",
	icon = "plus",
	render = function()
		return {
			text = "New project",
			title = "New project (Tern session)",
			command = "new_session",
		}
	end,
})
