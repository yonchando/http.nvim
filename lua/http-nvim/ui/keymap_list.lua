--- A floating list of the keymaps (`?` in the panel), by where they work.
local Popup = require("nui.popup")
local config = require("http-nvim.config")
local keymaps = require("http-nvim.keymaps")

local ns = config.ns

--- Show the keymaps in a popup; `q`, `<Esc>` or the `keymaps` key close it.
local function show()
    local rows = {}
    local width = 0
    for _, group in ipairs(keymaps.groups) do
        local entries = {}
        for _, action in ipairs(group.actions or {}) do
            local text = table.concat(keymaps.keys_of(action), " ")
            width = math.max(width, vim.fn.strdisplaywidth(text))
            table.insert(entries, { keys = text, desc = keymaps.describe(action) })
        end
        for _, fn in ipairs(group.api or {}) do
            width = math.max(width, vim.fn.strdisplaywidth(fn.name))
            table.insert(entries, { keys = fn.name, desc = fn.desc })
        end
        if #entries > 0 then
            table.insert(rows, { group = group.name, entries = entries })
        end
    end

    local lines, marks = {}, {}
    for i, row in ipairs(rows) do
        if i > 1 then
            table.insert(lines, "")
        end
        table.insert(lines, row.group)
        table.insert(marks, { #lines - 1, 0, #row.group, "httpNvimHeading" })
        for _, entry in ipairs(row.entries) do
            local pad = string.rep(" ", width - vim.fn.strdisplaywidth(entry.keys))
            table.insert(lines, "  " .. entry.keys .. pad .. "  " .. entry.desc)
            table.insert(marks, { #lines - 1, 2, 2 + #entry.keys, "httpNvimHelpTag" })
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
    keymaps.map("close", close, popup.bufnr)
    keymaps.map("keymaps", close, popup.bufnr)
    vim.keymap.set("n", "<Esc>", close, { buffer = popup.bufnr, desc = "http-nvim: Close" })
    popup:on("BufLeave", close, { once = true })
end

return {
    show = show,
}
