--- Highlighting the query of a URL (`?key=value&...`) on the request line of
--- request edit buffers, where the
--- tree-sitter `http` grammar gives the whole URL one capture. Edit buffers
--- also get every `{{key}}` highlighted, which the grammar captures only as
--- `@variable`, plain text in most colorschemes.

for group, link in pairs({
    httpNvimQueryDelimiter = "Delimiter",
    httpNvimQueryKey = "Identifier",
    httpNvimQueryValue = "String",
    httpNvimVariable = "Special",
}) do
    vim.api.nvim_set_hl(0, group, { link = link, default = true })
end

local ns = vim.api.nvim_create_namespace("http-nvim-query")

-- Above tree-sitter's highlights (100)
local priority = 150

local methods = {
    GET = true, POST = true, PUT = true, PATCH = true, DELETE = true,
    HEAD = true, OPTIONS = true, TRACE = true, CONNECT = true, WEBSOCKET = true,
}

---@alias QuerySpan { [1]: integer, [2]: integer, [3]: string|nil } Start, end (0-based, end-exclusive), group

--- Add `text` (at `start` in the URL) as spans of `group`, leaving each `{{...}}`
--- in it a span of its own without a group.
---@param out QuerySpan[]
---@param text string
---@param start integer
---@param group string
local function add_part(out, text, start, group)
    local pos = 1
    while pos <= #text do
        local open, close = text:find("{{.-}}", pos)
        if not open then
            table.insert(out, { start + pos - 1, start + #text, group })
            return
        end
        if open > pos then
            table.insert(out, { start + pos - 1, start + open - 1, group })
        end
        table.insert(out, { start + open - 1, start + close, nil })
        pos = close + 1
    end
end

--- The URL cut into spans, covering all of it: the part before the query (and a
--- `#fragment`) has no group, then the `?` and `&` delimiters, and each param's
--- key, `=` and value.
---@param url string
---@return QuerySpan[]
local function spans(url)
    local out = {}
    local query_start = url:find("?", 1, true)
    if not query_start then
        return { { 0, #url, nil } }
    end
    local fragment = url:find("#", query_start, true)
    local query_end = fragment and fragment - 1 or #url
    table.insert(out, { 0, query_start - 1, nil })
    local pos = query_start
    while pos <= query_end do
        -- The `?` or `&` at `pos`
        table.insert(out, { pos - 1, pos, "httpNvimQueryDelimiter" })
        local amp = url:find("&", pos + 1, true)
        local param_end = (amp and amp <= query_end) and amp - 1 or query_end
        local param = url:sub(pos + 1, param_end)
        local eq = param:find("=", 1, true)
        if eq then
            add_part(out, param:sub(1, eq - 1), pos, "httpNvimQueryKey")
            table.insert(out, { pos + eq - 1, pos + eq, "httpNvimQueryDelimiter" })
            add_part(out, param:sub(eq + 1), pos + eq, "httpNvimQueryValue")
        else
            add_part(out, param, pos, "httpNvimQueryKey")
        end
        pos = param_end + 1
    end
    if fragment then
        table.insert(out, { fragment - 1, #url, nil })
    end
    return out
end

--- Highlight each `{{key}}` in the buffer, and the query of each request line
--- (`METHOD url [HTTP/x]`).
---@param bufnr integer
local function highlight_buffer(bufnr)
    if not vim.api.nvim_buf_is_loaded(bufnr) then
        return
    end
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    for row, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
        for start, finish in line:gmatch("(){{.-}}()") do
            vim.api.nvim_buf_set_extmark(bufnr, ns, row - 1, start - 1, {
                end_col = finish - 1,
                hl_group = "httpNvimVariable",
                priority = priority,
            })
        end
        local method, url_col = line:match("^%s*(%u+)%s+()")
        if method and methods[method] then
            local url = line:sub(url_col):gsub("%s+HTTP/[%d%.]+%s*$", "")
            for _, span in ipairs(spans(url)) do
                if span[3] and span[2] > span[1] then
                    vim.api.nvim_buf_set_extmark(bufnr, ns, row - 1, url_col - 1 + span[1], {
                        end_col = url_col - 1 + span[2],
                        hl_group = span[3],
                        priority = priority,
                    })
                end
            end
        end
    end
end

--- Highlight the buffer's queries now and after each change.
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
    spans = spans,
    attach = attach,
}
