--- A floating list of the keymaps (`?` in the panel).
--- The keys are mapped where each buffer is made; keep `help_keys` in sync by hand.
local Popup = require("nui.popup")
local config = require("http-nvim.config")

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
    { key = "q",        desc = "[Response] Close, go back to the previous buffer" },
    { key = "<Esc>, q", desc = "[Popup] Close" },
}

--- Not mapped: the functions of `require("http-nvim")` to map yourself.
local api_keys = {
    { key = "open()",         desc = "Open the collection panel" },
    { key = "pick()",         desc = "Choose a collection and open it" },
    { key = "send()",         desc = "Send the request (edit buffer or panel)" },
    { key = "preview_last()", desc = "Show the last response again" },
    { key = "run_last()",     desc = "Send the last request again" },
}
-- stylua: ignore end

--- Show the keymaps in a popup; `q`, `<Esc>` or `?` close it.
local function show()
    local width = 0
    for _, list in ipairs({ help_keys, api_keys }) do
        for _, entry in ipairs(list) do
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
    for _, entry in ipairs(help_keys) do
        add(entry)
    end
    local title = 'Map yourself: require("http-nvim").…'
    table.insert(lines, "")
    table.insert(lines, title)
    table.insert(marks, { #lines - 1, 0, #title, "httpNvimHeading" })
    for _, entry in ipairs(api_keys) do
        add(entry)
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
        border = { style = "rounded", padding = { 0, 1 }, text = { top = " Keymaps " } },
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

return {
    show = show,
}
