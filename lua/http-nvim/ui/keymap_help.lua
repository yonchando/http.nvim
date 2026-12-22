--- Floating lists: the keymaps (`?` in the panel) and the script API (`?` in
--- request edit and scripts buffers).
--- The keys are mapped where each buffer is made; keep `help_keys` in sync by hand.
local Popup = require("nui.popup")
local config = require("http-nvim.config")
local dynamic = require("http-nvim.run.dynamic")

local ns = config.ns

-- stylua: ignore start
local help_keys = {
    { key = "?",        desc = "[Panel] Show the keymaps" },
    { key = "g?",       desc = "[Panel] Help" },
    { key = "<CR>",     desc = "[Panel] Expand or collapse a folder, send a request" },
    { key = "=",        desc = "[Panel] Expand or collapse a folder" },
    { key = "e",        desc = "[Panel] Edit" },
    { key = "E",        desc = "[Panel] Edit the scripts of the collection or folder" },
    { key = "a",        desc = "[Panel] Add a request or folder" },
    { key = "r",        desc = "[Panel] Rename" },
    { key = "D",        desc = "[Panel] Delete" },
    { key = "x",        desc = "[Panel] Cut" },
    { key = "c",        desc = "[Panel] Copy" },
    { key = "p",        desc = "[Panel] Paste" },
    { key = "<Esc>",    desc = "[Panel] Clear the clipboard" },
    { key = "]m",       desc = "[Panel] Move down" },
    { key = "[m",       desc = "[Panel] Move up" },
    { key = "u",        desc = "[Panel] Undo delete" },
    { key = "q",        desc = "[Panel] Close the panel" },
    { key = "<CR>",     desc = "[Request] Send the request" },
    { key = "?",        desc = "[Request] Show the script API (scripts buffers too)" },
    { key = "q",        desc = "[Response] Close, go back to the previous buffer" },
    { key = "<C-c>",    desc = "[Response] Cancel the running request, close the WebSocket" },
    { key = "i",        desc = "[Response] Write a WebSocket message" },
    { key = "<CR>",     desc = "[Message] Send the WebSocket message" },
    { key = "q",        desc = "[Message] Close the message window" },
    { key = "<Esc>, q", desc = "[Popup] Close" },
}

--- Not mapped: the functions of `require("http-nvim")` to map yourself.
local api_keys = {
    { key = "open()",         desc = "Open the collection panel" },
    { key = "pick()",         desc = "Choose a collection and open it" },
    { key = "send()",         desc = "Send the request (edit buffer or panel)" },
    { key = "preview_last()", desc = "Show the last response again" },
    { key = "run_last()",     desc = "Send the last request again" },
    { key = "cancel_last()",  desc = "Cancel the running request, close the WebSocket" },
}

--- What `run/handler.lua` reads; keep in sync with it and `lsp.lua`'s `script_items`.
--- `[<]` only in a pre-request script, `[>]` only in a response handler.
local script_keys = {
    { key = 'client.global.set("key", value)',    desc = "[Both] Set an environment variable (keeps its type)" },
    { key = 'client.global.secret("key", value)', desc = "[Both] Set a secret variable" },
    { key = 'client.global.get("key")',           desc = "[Both] A variable: the environment's or an earlier set's" },
    { key = 'request.headers.set("Name", value)', desc = "[<] Set a header of the request, for this send" },
    { key = "console.log(value, ...)",            desc = "[Both] Show values with vim.notify (objects as JSON)" },
    { key = "request.url",                        desc = "[Both] The request as sent: method, url, headers, body" },
    { key = "response",                           desc = "[>] The whole response: status, headers, cookies, body" },
    { key = 'response.body.a[0]["b"]',            desc = "[>] The JSON body; .length of a list" },
    { key = "response.status",                    desc = "[>] The status code" },
    { key = 'response.headers.valueOf("X")',      desc = "[>] A response header" },
    { key = "response.cookies()",                 desc = "[>] The cookies the response set, name to value" },
    { key = 'response.cookiesByName("sid")',      desc = "[>] The value of a cookie the response set" },
    { key = "decodeURIComponent(value)",          desc = "[Both] The value URL-decoded" },
    { key = "encodeURIComponent(value)",          desc = "[Both] The value URL-encoded" },
    { key = '"text" + 42 + ...',                  desc = "[Both] Literals and terms joined with +" },
}
-- stylua: ignore end

---@class HelpSection
---@field heading string|nil
---@field entries { key: string, desc: string }[]

--- Show `sections` in a popup; `q`, `<Esc>` or `?` close it.
---@param title string
---@param sections HelpSection[]
local function open_popup(title, sections)
    local width = 0
    for _, section in ipairs(sections) do
        for _, entry in ipairs(section.entries) do
            width = math.max(width, vim.fn.strdisplaywidth(entry.key))
        end
    end

    local lines, marks = {}, {}
    local function add(entry)
        local pad = string.rep(" ", width - vim.fn.strdisplaywidth(entry.key))
        local prefix = "  " .. entry.key .. pad .. "  "
        table.insert(lines, prefix .. entry.desc)
        table.insert(marks, { #lines - 1, 2, 2 + #entry.key, "httpNvimHelpTag" })
        local tag = entry.desc:match("^%[[^%]]*%]")
        if tag then
            table.insert(marks, { #lines - 1, #prefix, #prefix + #tag, "httpNvimHeading" })
        end
    end
    for i, section in ipairs(sections) do
        if i > 1 then
            table.insert(lines, "")
        end
        if section.heading then
            table.insert(lines, section.heading)
            table.insert(marks, { #lines - 1, 0, #section.heading, "httpNvimHeading" })
        end
        for _, entry in ipairs(section.entries) do
            add(entry)
        end
    end

    local text_width = 0
    for _, line in ipairs(lines) do
        text_width = math.max(text_width, vim.fn.strdisplaywidth(line))
    end
    local popup = Popup({
        enter = true,
        relative = "editor",
        position = "50%",
        size = {
            width = math.min(text_width + 2, math.floor(vim.o.columns * 0.8)),
            height = math.min(#lines, math.floor(vim.o.lines * 0.8)),
        },
        border = { style = "rounded", padding = { 0, 1 }, text = { top = title } },
        buf_options = { modifiable = true, readonly = false },
    })
    popup:mount()
    vim.api.nvim_buf_set_lines(popup.bufnr, 0, -1, false, lines)
    vim.bo[popup.bufnr].modifiable = false
    for _, mark in ipairs(marks) do
        vim.api.nvim_buf_set_extmark(popup.bufnr, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
    end

    local function close()
        popup:unmount()
    end
    popup:map("n", { "q", "<Esc>", "?" }, close, { noremap = true, nowait = true, desc = "http-nvim: Close" })
    popup:on("BufLeave", close, { once = true })
end

--- `?` in the panel: the keymaps.
local function show()
    open_popup(" Keymaps ", {
        { entries = help_keys },
        { heading = 'Map yourself: require("http-nvim").…', entries = api_keys },
    })
end

--- `?` in a request edit or scripts buffer: the script API and the dynamic variables.
local function show_script_api()
    local dynamic_keys = {}
    for _, name in ipairs(vim.fn.sort(vim.tbl_keys(dynamic.variables))) do
        local variable = dynamic.variables[name]
        local args = variable.args and "(" .. variable.args:gsub("%${%d+:([^}]*)}", "%1") .. ")" or ""
        table.insert(dynamic_keys, { key = name .. args, desc = variable.doc })
    end
    open_popup(" Script API ", {
        { heading = "In < {% %} (pre-request) and > {% %} (response handler)", entries = script_keys },
        { heading = "Dynamic variables (also {{$name}} in a request)", entries = dynamic_keys },
    })
end

return {
    show = show,
    show_script_api = show_script_api,
}
