--- WebSocket requests (`WEBSOCKET ws://...`), sent with websocat. The body holds
--- the messages to send on connection, separated by `===` lines; a
--- `=== wait-for-server` line waits for one server message before going on.
--- Messages typed afterwards (`ui/ws_compose.lua`) go through `send`.
local env = require("http-nvim.data.env")

local M = {}

--- A message in a WebSocket view's log.
---@class WsMessage
---@field dir "<"|">" Received or sent
---@field text string
---@field time string `HH:MM:SS`

--- A step of the messages written in the request.
---@alias WsStep { send: string }|{ wait: true }

--- The open connection, if any: one at a time, shown in the response buffer.
---@type { view: ResponseView, job: vim.SystemObj }|nil
local open = nil

--- The messages of a WebSocket request's body, in order. Lines starting with
--- `//` are comments; empty messages are skipped.
---@param raw string|nil
---@return WsStep[]
M.parse_messages = function(raw)
    local steps, current = {}, {}
    local function finish()
        while #current > 0 and vim.trim(current[1]) == "" do
            table.remove(current, 1)
        end
        while #current > 0 and vim.trim(current[#current]) == "" do
            table.remove(current)
        end
        if #current > 0 then
            table.insert(steps, { send = table.concat(current, "\n") })
        end
        current = {}
    end
    for _, line in ipairs(vim.split((raw or ""):gsub("\r\n", "\n"), "\n", { plain = true })) do
        local rest = line:match("^%s*===(.*)$")
        if rest then
            finish()
            if vim.trim((rest:gsub("//.*$", ""))) == "wait-for-server" then
                table.insert(steps, { wait = true })
            end
        elseif not line:match("^%s*//") then
            table.insert(current, line)
        end
    end
    finish()
    return steps
end

--- The handshake headers: the enabled ones, `{{key}}` filled in, without
--- `Content-Type`, which only says how to highlight the messages.
---@param request PostmanRequest|string
---@return { key: string, value: string }[]
M.headers = function(request)
    local out = {}
    if type(request) ~= "table" then
        return out
    end
    for _, header in ipairs(request.header or {}) do
        local key = env.expand_env(header.key)
        if not header.disabled and vim.trim(key):lower() ~= "content-type" then
            table.insert(out, { key = key, value = env.expand_env(header.value or "") })
        end
    end
    return out
end

---@param view ResponseView
---@param dir "<"|">"
---@param text string
local function add_message(view, dir, text)
    table.insert(view.messages, { dir = dir, text = text, time = os.date("%H:%M:%S") })
end

--- Open a WebSocket connection for `view` (its `request_line` holds the URL)
--- and send the request's messages. `show(view)` redraws it after each change.
---@param view ResponseView
---@param request PostmanRequest|string The request, with the pre-request scripts' headers
---@param url string `{{key}}` filled in
---@param show fun(view: ResponseView)
M.connect = function(view, request, url, show)
    M.close()
    if vim.fn.executable("websocat") == 0 then
        view.status = "websocat not found"
        view.ws_state = "failed"
        view.body = { "WebSocket requests need websocat in $PATH: https://github.com/vi/websocat" }
        show(view)
        vim.notify("http-nvim: websocat not found, needed for WebSocket requests", vim.log.levels.ERROR)
        return
    end
    -- `-0`: messages end with `\0` both ways, so they may span lines.
    -- `-v` says when the connection is up ("Connected to ws").
    local args = { "websocat", "-v", "--text", "--null-terminated" }
    for _, header in ipairs(M.headers(request)) do
        vim.list_extend(args, { "--header", header.key .. ": " .. header.value })
    end
    -- `--`: `--header` takes several values and would read the URL as one
    vim.list_extend(args, { "--", url })

    local steps = M.parse_messages(type(request) == "table" and request.body and request.body.mode == "raw"
        and request.body.raw or nil)
    local step, waiting = 1, 0
    local started = vim.uv.hrtime()
    local stdout, errors = "", {}
    local job

    local function flush()
        while step <= #steps do
            local next_step = steps[step]
            if next_step.wait then
                if waiting == 0 then
                    return
                end
                waiting = waiting - 1
            else
                local text = env.expand_env(next_step.send)
                job:write(text .. "\0")
                add_message(view, ">", text)
            end
            step = step + 1
        end
    end

    local on_stdout = vim.schedule_wrap(function(data)
        stdout = stdout .. data
        local received = false
        while true do
            local at = stdout:find("\0", 1, true)
            if not at then
                break
            end
            local text = stdout:sub(1, at - 1)
            stdout = stdout:sub(at + 1)
            -- websocat may end a message with two `\0`
            if text ~= "" then
                add_message(view, "<", text)
                -- Only a wait reached so far counts: a message before it doesn't
                if steps[step] and steps[step].wait then
                    waiting = waiting + 1
                end
                received = true
            end
        end
        if received then
            flush()
            show(view)
        end
    end)

    local on_stderr = vim.schedule_wrap(function(data)
        for _, line in ipairs(vim.split(data, "\n", { plain = true })) do
            if line:find("Connected to ws", 1, true) and not view.outcome then
                view.status = "Connected"
                view.ws_state = "open"
                show(view)
            elseif line ~= "" and not line:match("^%[") then
                table.insert(errors, line)
            end
        end
    end)

    local ok, result = pcall(vim.system, args, {
        stdin = true,
        text = true,
        stdout = function(_, data)
            if data then
                on_stdout(data)
            end
        end,
        stderr = function(_, data)
            if data then
                on_stderr(data)
            end
        end,
    }, vim.schedule_wrap(function(result)
        if open and open.job == job then
            open = nil
        end
        view.job = nil
        local elapsed = string.format("%.1f s", (vim.uv.hrtime() - started) / 1e9)
        view.ws_state = "closed"
        if view.outcome == "cancelled" then
            view.status = "Closed after " .. elapsed
        elseif result.code == 0 then
            view.status = "Closed by the server after " .. elapsed
        else
            view.status = "websocat failed (exit " .. result.code .. ") " .. elapsed
            view.ws_state = "failed"
        end
        view.body = errors
        show(view)
    end))
    if not ok then
        view.status = "websocat failed to start"
        view.ws_state = "failed"
        view.body = { tostring(result) }
        show(view)
        return
    end
    job = result
    view.job = job
    open = { view = view, job = job }
    -- websocat keeps what is written before the connection is up
    flush()
    show(view)
end

--- Whether `view` is the open connection.
---@param view ResponseView|nil
---@return boolean
M.is_open = function(view)
    return open ~= nil and (view == nil or open.view == view)
end

--- Send `text` on the open connection, `{{key}}` filled in.
---@param text string
---@param show fun(view: ResponseView)
---@return boolean sent
M.send = function(text, show)
    if not open then
        vim.notify("http-nvim: no WebSocket connection open", vim.log.levels.WARN)
        return false
    end
    text = env.expand_env(text)
    open.job:write(text .. "\0")
    add_message(open.view, ">", text)
    show(open.view)
    return true
end

--- Close the open connection, if any: closing websocat's input makes it send a
--- Close message; it is killed if it is still there a second later.
M.close = function()
    if not open then
        return
    end
    local job = open.job
    open.view.outcome = "cancelled"
    open = nil
    pcall(job.write, job, nil)
    vim.defer_fn(function()
        if not job:is_closing() then
            job:kill(15)
        end
    end, 1000)
end

return M
