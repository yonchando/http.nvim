--- The compose buffer: a message to send on the open WebSocket connection,
--- written in a split below the response buffer (`i` there). `<CR>` sends it.
local request = require("http-nvim.run.request")
local websocket = require("http-nvim.run.websocket")

local name = "http-nvim-ws-message://Message"
local height = 6

---@type integer|nil
local bufnr = nil

--- Close the windows showing the compose buffer in the current tab page.
local function close()
    for _, win in ipairs(vim.fn.win_findbuf(bufnr or -1)) do
        if vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
            pcall(vim.api.nvim_win_close, win, false)
        end
    end
end

--- Send the whole buffer as one message and empty it.
local function send()
    if not bufnr then
        return
    end
    local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
    if vim.trim(text) == "" then
        vim.notify("http-nvim: the message is empty")
        return
    end
    if request.send_message(text) then
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
    end
end

---@return integer
local function get_buf()
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
        return bufnr
    end
    local old = vim.fn.bufnr(name)
    if old > 0 then
        vim.api.nvim_buf_delete(old, { force = true })
    end
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(bufnr, name)
    vim.bo[bufnr].bufhidden = "hide"
    vim.bo[bufnr].swapfile = false
    vim.bo[bufnr].filetype = "json"
    vim.keymap.set("n", "<CR>", send, { buffer = bufnr, desc = "http-nvim: Send the message" })
    vim.keymap.set("n", "q", close, { buffer = bufnr, desc = "http-nvim: Close the message window" })
    return bufnr
end

--- Open the compose buffer below the current window (the response buffer's),
--- or go to it if it is already on screen. Refused without an open connection.
local function open()
    if not websocket.is_open() then
        vim.notify("http-nvim: no WebSocket connection open", vim.log.levels.WARN)
        return
    end
    local buf = get_buf()
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        if vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage() then
            vim.api.nvim_set_current_win(win)
            vim.cmd.startinsert()
            return
        end
    end
    vim.api.nvim_open_win(buf, true, { split = "below", height = height })
    vim.wo.winfixheight = true
    vim.cmd.startinsert()
end

return {
    open = open,
}
