local collections = require("http-nvim.data.collections")
local config = require("http-nvim.config")
local cookies = require("http-nvim.data.cookies")
local edit = require("http-nvim.ui.edit")
local panel = require("http-nvim.ui.panel")
local request = require("http-nvim.run.request")
local state = require("http-nvim.state")
-- Registers `state.hooks.show_response`, which shows what `request` sends
require("http-nvim.ui.response")

local M = {}

--- Open the collection panel, asking which collection to use if none is selected.
M.open = panel.open

--- Ask which collection to use, then open it in the panel.
M.pick = function()
	collections.pick(panel.open)
end

--- Create a collection folder in `collection_dir`.
---@param name string
M.create = function(name)
	collections.create(name)
end

--- Show the last request and its response again, without sending it.
M.preview_last = request.preview_last

--- Send the last request again, with the current environment values.
M.run_last = request.run_last

--- Stop the last request while it waits for its response.
M.cancel_last = request.cancel_last

--- Show the selected collection's cookies in a floating window, values masked.
M.show_cookies = cookies.show

--- Delete the selected collection's cookie jar.
M.clear_cookies = cookies.clear

--- Remove the cookies named `name` from the selected collection's jar.
---@param name string
M.delete_cookie = function(name)
	cookies.delete(name)
end

--- Open the selected collection's cookie jar file.
M.edit_cookies = cookies.edit

--- Send the request: the request edit buffer as it is now (saved or not), or the
--- request under the cursor in the panel.
M.send = function()
	local bufnr = vim.api.nvim_get_current_buf()
	if edit.send_buffer(bufnr) then
		return
	end
	if state.split and bufnr == state.split.bufnr and panel.send_at_cursor() then
		return
	end
	vim.notify("http-nvim: no request here to send")
end

---@class HttpNvimOptions
---@field collection_dir string|nil Folder holding one folder per collection; defaults to `stdpath("data")/http-nvim/collections`
---@field lsp { autotrigger: boolean|nil }|false|nil Completion in request edit buffers; `autotrigger` opens Neovim's own menu while typing, `false` turns it off
---@field format_on_save boolean|nil Format the JSON body when a request edit buffer is saved; defaults to true
---@field timeout integer|false|nil Stop a request still running after this many ms; `false` (the default) for no timeout
---@field panel { position: "left"|"right"|"top"|"bottom"|nil, size: integer|string|nil }|nil Where the panel opens and its size; defaults to `{ position = "right", size = 65 }`

--- Configure the plugin. `collection_dir` may use `~` and environment variables.
---@param opts HttpNvimOptions|nil
M.setup = function(opts)
	opts = opts or {}
	vim.validate("collection_dir", opts.collection_dir, "string", true)
	vim.validate("lsp", opts.lsp, { "table", "boolean" }, true)
	vim.validate("format_on_save", opts.format_on_save, "boolean", true)
	vim.validate("panel", opts.panel, "table", true)
	vim.validate("timeout", opts.timeout, function(v)
		return v == nil or v == false or (type(v) == "number" and v > 0)
	end, "a number of ms above 0, or false")
	if opts.panel then
		vim.validate("panel.position", opts.panel.position, function(v)
			return v == nil or vim.list_contains({ "left", "right", "top", "bottom" }, v)
		end, "one of left, right, top, bottom")
		vim.validate("panel.size", opts.panel.size, function(v)
			return v == nil or (type(v) == "number" and v > 0) or (type(v) == "string" and v:match("^%d+%%$") ~= nil)
		end, 'a positive number of columns/lines or a percentage like "30%"')
		config.panel = vim.tbl_extend("force", config.panel, opts.panel)
	end
	if opts.collection_dir then
		config.collection_dir = (vim.fn.fnamemodify(vim.fn.expand(opts.collection_dir), ":p"):gsub("/$", ""))
	end
	if opts.lsp ~= nil then
		config.lsp = opts.lsp and { autotrigger = type(opts.lsp) == "table" and opts.lsp.autotrigger == true } or false
	end
	if opts.format_on_save ~= nil then
		config.format_on_save = opts.format_on_save
	end
	if opts.timeout ~= nil then
		config.timeout = opts.timeout or nil
	end
	if opts.keymaps ~= nil then
		vim.notify(
			"http-nvim: the keymaps option was removed; map require('http-nvim') functions"
				.. " with vim.keymap.set, see :h http-nvim-keymaps",
			vim.log.levels.WARN
		)
	end
end

return M
