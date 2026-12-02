--- The plugin's keys: buffer-local and fixed. Nothing is mapped globally; map the
--- functions of `require("http-nvim")` yourself with `vim.keymap.set`.

---@type table<string, string|string[]>
local keys = {
	-- Panel
	help = "g?",
	keymaps = "?",
	activate = "<CR>",
	toggle = "=",
	add = "a",
	cut = "x",
	copy = "c",
	paste = "p",
	cancel_clipboard = "<Esc>",
	move_down = "]m",
	move_up = "[m",
	edit = "e",
	edit_scripts = "E",
	rename = "r",
	delete = "D",
	undo = "u",
	-- Request edit buffer
	send = "<CR>",
	-- Response buffer and popups
	close = "q",
}

local descriptions = {
	help = "Help",
	keymaps = "Show the keymaps",
	activate = "Expand or collapse a folder, send a request",
	toggle = "Expand or collapse a folder",
	add = "Add a request or folder",
	cut = "Cut",
	copy = "Copy",
	paste = "Paste",
	cancel_clipboard = "Clear the clipboard",
	move_down = "Move down",
	move_up = "Move up",
	edit = "Edit",
	edit_scripts = "Edit the scripts of the collection or folder",
	rename = "Rename",
	delete = "Delete",
	undo = "Undo delete",
	send = "Send the request",
	close = "Close the popup; leave the response for the previous buffer",
}

--- What the keymap list (`?`) shows: the keys by buffer, then the functions to
--- map yourself.
---@type { name: string, actions: string[]|nil, api: { name: string, desc: string }[]|nil }[]
local groups = {
	{
		name = "Panel",
		actions = {
			"keymaps",
			"help",
			"activate",
			"toggle",
			"edit",
			"edit_scripts",
			"add",
			"rename",
			"delete",
			"cut",
			"copy",
			"paste",
			"cancel_clipboard",
			"move_down",
			"move_up",
			"undo",
		},
	},
	{ name = "Request edit buffer", actions = { "send" } },
	{ name = "Response buffer", actions = { "close" } },
	{
		name = 'Map yourself: require("http-nvim").…',
		api = {
			{ name = "open()", desc = "Open the collection panel" },
			{ name = "pick()", desc = "Choose a collection and open it" },
			{ name = "send()", desc = "Send the request (edit buffer or panel)" },
			{ name = "preview_last()", desc = "Show the last response again" },
			{ name = "run_last()", desc = "Send the last request again" },
		},
	},
}

--- The keys of `action`, e.g. `{ "g?" }`.
---@param action string
---@return string[]
local function keys_of(action)
	local lhs = keys[action]
	return type(lhs) == "table" and lhs or { lhs }
end

---@param action string
---@return string
local function describe(action)
	return descriptions[action]
end

--- Map `action`'s keys in normal mode in `bufnr`.
---@param action string
---@param rhs function
---@param bufnr integer
local function map(action, rhs, bufnr)
	for _, lhs in ipairs(keys_of(action)) do
		vim.keymap.set("n", lhs, rhs, { buffer = bufnr, desc = "http-nvim: " .. descriptions[action] })
	end
end

return {
	groups = groups,
	keys_of = keys_of,
	describe = describe,
	map = map,
}
