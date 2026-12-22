--- The main area: the windows that are not the panel and not floating, where edit
--- buffers and the response buffer go.
local config = require("http-nvim.config")
local state = require("http-nvim.state")

--- A window of the main area in the current tab page.
---@param win integer
---@return boolean
local function is_main_win(win)
    local panel_win = state.split and state.split.winid
    return win ~= 0 and win ~= panel_win and vim.api.nvim_win_is_valid(win)
        and vim.api.nvim_win_get_tabpage(win) == vim.api.nvim_get_current_tabpage()
        and vim.api.nvim_win_get_config(win).relative == ""
end

--- Showing the response buffer or the WebSocket compose buffer below it.
---@param win integer
---@return boolean
local function shows_response(win)
    local buf = vim.api.nvim_win_get_buf(win)
    return vim.bo[buf].filetype == "http-nvim-response"
        or vim.api.nvim_buf_get_name(buf) == "http-nvim-ws-message://Message"
end

--- The current window if it is in the main area, else the window used before it,
--- else any main-area window; nil when only the panel is open. A window showing
--- the response buffer (or the WebSocket compose buffer) is only taken when there
--- is no other.
---@return integer|nil
local function main_win()
    local candidates = { vim.api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr("#")) }
    vim.list_extend(candidates, vim.api.nvim_tabpage_list_wins(0))
    for _, allow_response in ipairs({ false, true }) do
        for _, win in ipairs(candidates) do
            if is_main_win(win) and (allow_response or not shows_response(win)) then
                return win
            end
        end
    end
    return nil
end

--- A new main-area window when only the panel is open, filling the screen: split
--- it and give it back its size. Returns the new window, which is current.
---@return integer
local function split_panel()
    local panel_win = state.split.winid
    vim.api.nvim_set_current_win(panel_win)
    local position = config.panel.position
    local vertical = position == "left" or position == "right"
    local size = config.panel.size
    if type(size) == "string" then
        size = math.floor((vertical and vim.o.columns or vim.o.lines) * tonumber(size:sub(1, -2)) / 100)
    end
    local side = (position == "left" or position == "top") and "botright " or "topleft "
    vim.cmd(side .. (vertical and "vsplit" or "split"))
    if vertical then
        vim.api.nvim_win_set_width(panel_win, size)
    else
        vim.api.nvim_win_set_height(panel_win, size)
    end
    return vim.api.nvim_get_current_win()
end

--- A main-area window, made if there is none (see `main_win`).
---@return integer
local function main_win_or_split()
    return main_win() or split_panel()
end

return {
    is_main_win = is_main_win,
    main_win = main_win,
    main_win_or_split = main_win_or_split,
}
