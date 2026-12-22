--- Options set by `setup()`, and the extmark namespace.
---@class Config
---@field ns integer Extmark namespace for the panel and the response layout
---@field collection_dir string Folder holding one folder per collection, set by `setup({ collection_dir })`
---@field lsp { autotrigger: boolean }|false Completion server for edit buffers, set by `setup({ lsp })`; false when off
---@field format_on_save boolean Format a request's JSON body when its edit buffer is saved, set by `setup({ format_on_save })`
---@field panel { position: "left"|"right"|"top"|"bottom", size: integer|string } Where the panel opens and its width (or height), set by `setup({ panel })`
---@field timeout integer|nil Stop a request still running after this many ms, set by `setup({ timeout })`; nil for none
local M = {
    ns = vim.api.nvim_create_namespace("http-nvim"),
    collection_dir = vim.fn.stdpath("data") .. "/http-nvim/collections",
    lsp = { autotrigger = false },
    format_on_save = true,
    panel = { position = "right", size = 65 },
}

return M
