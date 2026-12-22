--- The response buffer: one buffer, reused for every request sent, shown in the
--- main-area window like an edit buffer. It shows the method and URL, the request
--- headers (with the body as sent), the response headers, then the body, which
--- is highlighted as JSON or HTML by that language's tree-sitter parser. For a
--- WebSocket request, the messages sent and received take the body's place.
local config = require("http-nvim.config")
local json = require("http-nvim.format.json")
local state = require("http-nvim.state")
local window = require("http-nvim.ui.window")

local ns = config.ns
local name = "http-nvim-response://Response"

for group, link in pairs({
    -- Also used by the panel's syntax file
    httpNvimMethod = "Keyword",
    httpNvimResponsePrefix = "Comment",
    httpNvimResponseHeader = "Identifier",
    httpNvimResponseStartLine = "Title",
    httpNvimResponseOk = "DiagnosticOk",
    httpNvimResponseWarn = "DiagnosticWarn",
    httpNvimResponseError = "DiagnosticError",
    httpNvimResponsePending = "Comment",
    httpNvimWsSent = "DiagnosticInfo",
    httpNvimWsReceived = "DiagnosticOk",
}) do
    vim.api.nvim_set_hl(0, group, { link = link, default = true })
end

---@type integer|nil
local bufnr = nil
--- The view last drawn, to put the cursor back on top for a new one
---@type ResponseView|nil
local shown = nil

--- Go back to the buffer the window showed before the response (its alternate
--- buffer), else the previous listed one, else a new empty one. The window
--- stays: it is the main area.
local function close()
    local current = vim.api.nvim_get_current_buf()
    local alt = vim.fn.bufnr("#")
    if alt > 0 and alt ~= current and vim.api.nvim_buf_is_loaded(alt) then
        vim.api.nvim_set_current_buf(alt)
        return
    end
    pcall(vim.cmd.bprevious)
    if vim.api.nvim_get_current_buf() == current then
        vim.cmd.enew()
    end
end

---@return integer
local function get_buf()
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
        -- Listed again after a `:bdelete`, which only unlists it
        vim.bo[bufnr].buflisted = true
        return bufnr
    end
    -- A leftover with the name, e.g. after `:bwipeout` of a loaded one in another way
    local old = vim.fn.bufnr(name)
    if old > 0 then
        vim.api.nvim_buf_delete(old, { force = true })
    end
    bufnr = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(bufnr, name)
    vim.bo[bufnr].bufhidden = "hide"
    vim.bo[bufnr].swapfile = false
    vim.bo[bufnr].modifiable = false
    vim.bo[bufnr].filetype = "http-nvim-response"
    vim.keymap.set("n", "q", close, { buffer = bufnr, desc = "http-nvim: Close, go back to the previous buffer" })
    vim.keymap.set("n", "<C-c>", function()
        -- Required here: run/request.lua reaches this module through a hook
        require("http-nvim.run.request").cancel_last()
    end, { buffer = bufnr, desc = "http-nvim: Cancel the running request, close the WebSocket" })
    vim.keymap.set("n", "i", function()
        require("http-nvim.ui.ws_compose").open()
    end, { buffer = bufnr, desc = "http-nvim: Write a WebSocket message" })
    return bufnr
end

--- The highlight group of the status, by its code.
---@param view ResponseView
---@return string
local function status_group(view)
    if view.websocket then
        return ({
            connecting = "httpNvimResponsePending",
            open = "httpNvimResponseOk",
            failed = "httpNvimResponseError",
        })[view.ws_state] or "httpNvimResponseWarn"
    end
    if view.status == "Sending..." then
        return "httpNvimResponsePending"
    elseif view.outcome then
        return "httpNvimResponseWarn"
    elseif not view.code or view.code >= 500 then
        return "httpNvimResponseError"
    elseif view.code >= 300 then
        return "httpNvimResponseWarn"
    end
    return "httpNvimResponseOk"
end

--- Highlight a block of `> ` or `< ` lines starting at row `first`: the prefixes,
--- each request or status line, and the header names (not the body as sent).
---@param buf integer
---@param first integer 0-based row
---@param lines string[]
local function highlight_headers(buf, first, lines)
    local start_line, in_body = true, false
    for i, line in ipairs(lines) do
        local row = first + i - 1
        if line == "" then
            -- A blank line between two responses, e.g. after a redirect
            start_line, in_body = true, false
        else
            vim.api.nvim_buf_set_extmark(buf, ns, row, 0, { end_col = 1, hl_group = "httpNvimResponsePrefix" })
            if line == ">" then
                -- The body as sent follows
                in_body = true
            elseif start_line then
                vim.api.nvim_buf_set_extmark(buf, ns, row, 2, { end_col = #line, hl_group = "httpNvimResponseStartLine" })
                start_line = false
            elseif not in_body then
                local header = line:match("^[<>] ([^:%s]+):")
                if header then
                    vim.api.nvim_buf_set_extmark(buf, ns, row, 2, { end_col = 2 + #header, hl_group = "httpNvimResponseHeader" })
                end
            end
        end
    end
end

--- Highlight rows with the tree-sitter parser of `lang`, one region per
--- `{ first, last }` (0-based, inclusive); without a parser (or without `lang`)
--- they are plain text.
---@param buf integer
---@param ranges { [1]: integer, [2]: integer }[]
---@param lang "json"|"html"|nil
local function highlight_body(buf, ranges, lang)
    vim.treesitter.stop(buf)
    vim.b[buf].http_nvim_body_lang = lang
    if not lang or #ranges == 0 then
        return
    end
    local ok, parser = pcall(vim.treesitter.get_parser, buf, lang, { error = false })
    if not ok or not parser then
        return
    end
    local regions = {}
    for _, range in ipairs(ranges) do
        local last_line = vim.api.nvim_buf_get_lines(buf, range[2], range[2] + 1, false)[1] or ""
        table.insert(regions, { { range[1], 0, range[2], #last_line } })
    end
    parser:set_included_regions(regions)
    vim.treesitter.highlighter.new(parser)
end

--- The lines of the WebSocket messages, each under a `>> time` (sent) or
--- `<< time` (received) line, JSON laid out. Rows are 0-based, counted from `row`.
---@param messages WsMessage[]
---@param row integer 0-based row of the first line
---@return string[] lines, { [1]: integer, [2]: integer }[] json_ranges, { [1]: integer, [2]: string }[] marks Row and group of each `>>`/`<<` line
local function message_lines(messages, row)
    local lines, ranges, marks = {}, {}, {}
    for i, message in ipairs(messages) do
        if i > 1 then
            table.insert(lines, "")
        end
        table.insert(marks, { row + #lines, message.dir == ">" and "httpNvimWsSent" or "httpNvimWsReceived" })
        table.insert(lines, message.dir .. message.dir .. " " .. message.time)
        local text = message.text
        local is_json = text:match("^%s*[{%[]") and not json.first_error(json.check(text))
        if is_json then
            text = json.format(text, "  ") or text
        end
        local first = row + #lines
        vim.list_extend(lines, vim.split((text:gsub("\r\n", "\n")), "\n", { plain = true }))
        if is_json then
            table.insert(ranges, { first, row + #lines - 1 })
        end
    end
    return lines, ranges, marks
end

--- The window showing the response in the current tab page, else the main-area
--- window (see `window.main_win`), which then shows it in place of its buffer.
---@param buf integer
---@return integer
local function get_win(buf)
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        if vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
            return win
        end
    end
    local from = vim.api.nvim_get_current_win()
    local win = window.main_win_or_split()
    vim.api.nvim_win_set_buf(win, buf)
    if vim.api.nvim_win_is_valid(from) then
        vim.api.nvim_set_current_win(from)
    end
    return win
end

--- Draw `view` in the response buffer. With `reveal`, also show it (in the
--- main-area window) and move the cursor there. Without, a buffer on screen is
--- only redrawn and a hidden one filled in the background: leaving it doesn't
--- bring it back when the response arrives.
---@param view ResponseView
---@param reveal boolean
local function show(view, reveal)
    local buf = get_buf()
    local lines = { view.request_line }
    local headers_at = {}
    for _, block in ipairs({ view.request_headers, view.response_headers }) do
        if #block > 0 then
            table.insert(lines, "")
            table.insert(headers_at, { #lines, block })
            vim.list_extend(lines, block)
        end
    end
    local body_ranges, message_marks = {}, {}
    local body_lang = view.body_lang
    if view.messages and #view.messages > 0 then
        table.insert(lines, "")
        local more
        more, body_ranges, message_marks = message_lines(view.messages, #lines)
        vim.list_extend(lines, more)
        body_lang = "json"
    end
    if #view.body > 0 then
        table.insert(lines, "")
        if not view.websocket then
            body_ranges = { { #lines, #lines + #view.body - 1 } }
        end
        vim.list_extend(lines, view.body)
    end

    -- Windows whose cursor is on the last line follow new lines, as WebSocket messages arrive
    local following = {}
    if shown == view then
        local count = vim.api.nvim_buf_line_count(buf)
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            if vim.api.nvim_win_get_cursor(win)[1] == count then
                table.insert(following, win)
            end
        end
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false

    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, {
        end_col = #view.request_line:match("^%S*"),
        hl_group = "httpNvimMethod",
        virt_text = { { "  " .. view.status, status_group(view) } },
    })
    for _, at in ipairs(headers_at) do
        highlight_headers(buf, at[1], at[2])
    end
    for _, mark in ipairs(message_marks) do
        vim.api.nvim_buf_set_extmark(buf, ns, mark[1], 0, { end_col = #lines[mark[1] + 1], hl_group = mark[2] })
    end
    highlight_body(buf, body_ranges, body_lang)
    for _, win in ipairs(following) do
        vim.api.nvim_win_set_cursor(win, { #lines, 0 })
    end

    if not reveal then
        return
    end
    local win = get_win(buf)
    if shown ~= view then
        vim.api.nvim_win_set_cursor(win, { 1, 0 })
        shown = view
    end
    vim.api.nvim_set_current_win(win)
end

state.hooks.show_response = show

return {
    show = show,
}
