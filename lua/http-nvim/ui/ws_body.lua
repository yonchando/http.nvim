--- Highlighting the body of a `WEBSOCKET` request in request edit buffers.
--- The tree-sitter `http` grammar reads the whole body as one JSON document
--- (when it starts with `{`) or as raw text, so the `===` separators break it.
--- Here each message is highlighted on its own (JSON ones by a `json` string
--- parser), with the `===` lines (and a `wait-for-server` or `// ...` after
--- them) and `//` comments, as extmarks above the http highlighter.

local lsp = require("http-nvim.lsp")

for group, link in pairs({
    httpNvimWsSeparator = "Delimiter",
    httpNvimWsKeyword = "Keyword",
}) do
    vim.api.nvim_set_hl(0, group, { link = link, default = true })
end

local ns = vim.api.nvim_create_namespace("http-nvim-ws-body")

-- Above tree-sitter's highlights (100), below `ui/query.lua`'s (150)
local priority = 110

---@param bufnr integer
---@param row integer 0-based
---@param col integer
---@param end_row integer
---@param end_col integer
---@param group string
local function mark(bufnr, row, col, end_row, end_col, group)
    vim.api.nvim_buf_set_extmark(bufnr, ns, row, col, {
        end_row = end_row,
        end_col = end_col,
        hl_group = group,
        priority = priority,
    })
end

-- Captures that are no colors (`conceal` hides quotes with `conceallevel`)
local not_colors = { conceal = true, spell = true, nospell = true }

--- Highlight the JSON message on rows `first..last` (1-based) of `lines`.
---@param bufnr integer
---@param lines string[]
---@param first integer
---@param last integer
local function highlight_json(bufnr, lines, first, last)
    local text = table.concat(vim.list_slice(lines, first, last), "\n")
    local ok, parser = pcall(vim.treesitter.get_string_parser, text, "json")
    if not ok or not parser then
        return
    end
    local query = vim.treesitter.query.get("json", "highlights")
    if not query then
        return
    end
    local tree = parser:parse()[1]
    if not tree then
        return
    end
    for id, node in query:iter_captures(tree:root(), text) do
        local name = query.captures[id]
        if name:sub(1, 1) ~= "_" and not not_colors[name] then
            local row, col, end_row, end_col = node:range()
            mark(bufnr, first - 1 + row, col, first - 1 + end_row, end_col, "@" .. name .. ".json")
        end
    end
end

--- Highlight the WebSocket messages of the buffer, if it holds one.
---@param bufnr integer
local function highlight_buffer(bufnr)
    if not vim.api.nvim_buf_is_loaded(bufnr) then
        return
    end
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local _, ws = lsp.json_bodies(lines)
    for _, row in ipairs(ws.separators) do
        local line = lines[row]
        local from, to = line:find("===", 1, true)
        mark(bufnr, row - 1, from - 1, row - 1, to, "httpNvimWsSeparator")
        local word_from, word_to = line:find("wait%-for%-server", to + 1)
        if word_from then
            mark(bufnr, row - 1, word_from - 1, row - 1, word_to, "httpNvimWsKeyword")
        end
        local comment = line:find("//", to + 1, true)
        if comment then
            mark(bufnr, row - 1, comment - 1, row - 1, #line, "Comment")
        end
    end
    for _, row in ipairs(ws.comments) do
        mark(bufnr, row - 1, 0, row - 1, #lines[row], "Comment")
    end
    for _, message in ipairs(ws.messages) do
        if message.json then
            highlight_json(bufnr, lines, message.first, message.last)
        end
    end
end

--- Highlight the buffer's WebSocket messages now and after each change.
---@param bufnr integer
local function attach(bufnr)
    highlight_buffer(bufnr)
    local pending = false
    vim.api.nvim_buf_attach(bufnr, false, {
        on_lines = function()
            if not pending then
                pending = true
                vim.schedule(function()
                    pending = false
                    highlight_buffer(bufnr)
                end)
            end
        end,
    })
end

return {
    attach = attach,
}
