--- Sending requests with curl. The response is shown by `ui/response.lua`,
--- through `state.hooks.show_response`.
local collection = require("http-nvim.data.collection")
local config = require("http-nvim.config")
local env = require("http-nvim.data.env")
local handler = require("http-nvim.run.handler")
local json = require("http-nvim.format.json")
local jetbrains = require("http-nvim.format.jetbrains")
local state = require("http-nvim.state")
local websocket = require("http-nvim.run.websocket")

local expand_env = env.expand_env

--- The last request sent, for `preview_last` and `run_last`
---@type ResponseView|nil
local last_view = nil

--- What a sent request shows, kept so `preview_last` can show it again.
---@class ResponseView
---@field request PostmanRequest|string The request as sent, before `{{key}}` replacement
---@field scripts RequestScripts|nil Scripts run around it, sent again with it
---@field node PostmanItem|nil The collection item it came from, re-read by `run_last`
---@field request_line string Method and URL, as sent
---@field status string "Sending...", "HTTP 200 12 ms" or "curl failed (exit 6) 3 ms"
---@field code integer|nil The HTTP status code once the response arrived
---@field request_headers string[] curl's `> ` lines, with the body as sent after them
---@field response_headers string[] curl's `< ` lines
---@field body string[] The response body (JSON laid out), or curl's error
---@field body_lang "json"|"html"|nil Language of the body, highlighted with its tree-sitter parser
---@field job vim.async.Task|vim.SystemObj|nil While the request runs: the task running curl (Neovim 0.13+), else curl's process
---@field outcome "cancelled"|"timeout"|nil Why the request stopped early, so the status says so
---@field websocket boolean|nil A `WEBSOCKET` request: `messages` instead of a response
---@field messages WsMessage[]|nil The WebSocket messages sent and received, in order
---@field ws_state "connecting"|"open"|"closed"|"failed"|nil Where the WebSocket connection stands

--- Scripts run around a request, in order.
---@class RequestScripts
---@field prerequest string[][] Before it is sent
---@field test string[][] After its response

--- The scripts around a request: the collection's, then each folder's from the
--- outermost, then the request's own: `own`, or else the item's saved ones.
---@param node PostmanItem|nil
---@param own { prerequest: string[]|nil, test: string[]|nil }|nil
---@return RequestScripts
local function scripts_for(node, own)
    own = own or (node and {
        prerequest = jetbrains.script_of(node, "prerequest"),
        test = jetbrains.script_of(node, "test"),
    }) or {}
    local scripts = { prerequest = {}, test = {} }
    local owners = node and collection.ancestors(node) or {}
    for listen, list in pairs(scripts) do
        for _, owner in ipairs(owners) do
            local script = jetbrains.script_of(owner, listen)
            if script then
                table.insert(list, script)
            end
        end
        if own[listen] then
            table.insert(list, own[listen])
        end
    end
    return scripts
end

--- curl arguments for a request, with `{{key}}` replaced from the environment.
--- Only a raw body is sent; other body modes are skipped.
---@param request PostmanRequest|string
---@return string[] args, string method, string url, string|nil body The body as sent
local function curl_args(request)
    local method = type(request) == "table" and request.method or "GET"
    local sent_body
    -- Postman URLs may hold spaces and `[]` (e.g. `?q=["a", "b"]`): encode the spaces, and
    -- `--globoff` stops curl reading `[...]` as a range
    local url = expand_env(jetbrains.url_of(request)):gsub(" ", "%%20")
    -- The status code goes on a last line of its own, after the body
    local args = {
        "curl", "--silent", "--show-error", "--verbose", "--globoff",
        "--request", method, "--write-out", "\n%{http_code}",
    }
    -- Cookies are kept between requests, in a jar per collection
    if state.cookie_path then
        vim.list_extend(args, { "--cookie", state.cookie_path, "--cookie-jar", state.cookie_path })
    end
    if type(request) == "table" then
        for _, header in ipairs(request.header or {}) do
            if not header.disabled then
                table.insert(args, "--header")
                table.insert(args, expand_env(header.key) .. ": " .. expand_env(header.value or ""))
            end
        end
        local body = request.body
        if body and body.mode == "raw" and body.raw and body.raw ~= "" then
            sent_body = expand_env(body.raw)
            table.insert(args, "--data-binary")
            table.insert(args, sent_body)
        end
    end
    table.insert(args, "--")
    table.insert(args, url)
    return args, method, url, sent_body
end

--- The request for a script's `request` value: as sent, `{{key}}` filled in.
---@param request PostmanRequest|string
---@return HandlerRequest
local function handler_request(request)
    local _, method, url, body = curl_args(request)
    local headers = vim.empty_dict()
    if type(request) == "table" then
        for _, header in ipairs(request.header or {}) do
            if not header.disabled then
                headers[expand_env(header.key)] = expand_env(header.value or "")
            end
        end
    end
    local ok, decoded = pcall(vim.json.decode, body or "", { luanil = { object = true, array = true } })
    return { method = method, url = url, headers = headers, body = (ok and decoded ~= nil) and decoded or body }
end

--- Warn when the request says its body is JSON (`Content-Type: application/json`
--- or `...+json`) but the body as sent does not parse: servers then read no body.
---@param args string[] From `curl_args`
---@param body string|nil
local function check_json_body(args, body)
    if not body or vim.trim(body) == "" then
        return
    end
    local content_type
    for i, arg in ipairs(args) do
        if arg == "--header" then
            local name, value = (args[i + 1] or ""):match("^([^:]+):%s*(.*)$")
            if name and vim.trim(name):lower() == "content-type" then
                content_type = value:lower()
            end
        end
    end
    -- The media type, without parameters such as `; charset=utf-8`
    if not content_type or not vim.trim(content_type:match("^[^;]*")):match("[/+]json$") then
        return
    end
    local err = json.first_error(json.check(body))
    if err then
        local line, col = json.position(body, err.s)
        vim.notify(("http-nvim: the body is not valid JSON, though Content-Type is %s: line %d, column %d: %s")
            :format(content_type, line + 1, col + 1, err.message), vim.log.levels.WARN)
    end
end

--- Put the body as sent below the request headers (the first `> ` block): curl's
--- `--verbose` only says how many bytes it sent.
---@param headers string[] From `split_verbose`
---@param body string|nil
---@return string[]
local function with_sent_body(headers, body)
    if not body or body == "" then
        return headers
    end
    local lines = vim.split((body:gsub("\r\n", "\n")), "\n", { plain = true })
    local at = 0
    for i, line in ipairs(headers) do
        if line:sub(1, 2) ~= "> " then
            break
        end
        at = i
    end
    local out = vim.list_slice(headers, 1, at)
    table.insert(out, ">")
    for _, line in ipairs(lines) do
        table.insert(out, "> " .. line)
    end
    return vim.list_extend(out, headers, at + 1)
end

--- Split curl's `--verbose` stderr into the request headers (`> ` lines), the
--- response headers (`< ` lines; after a redirect or a `100 Continue`, each response
--- with a blank line between) and the other lines, e.g. its error message.
--- Connection details (`* ` lines) and curl's `Note:` hints are dropped.
---@param stderr string
---@return string[] request_headers, string[] response_headers, string[] others
local function split_verbose(stderr)
    local sent, received, others = {}, {}, {}
    local last
    for _, line in ipairs(vim.split(stderr, "\n", { plain = true })) do
        line = line:gsub("\r$", "")
        local prefix = line:sub(1, 2)
        if line == "> " or line == "< " then
            -- Blank line ending the headers
        elseif prefix == "> " or prefix == "< " then
            local list = prefix == "> " and sent or received
            if last and last ~= prefix and #list > 0 then
                table.insert(list, "")
            end
            last = prefix
            table.insert(list, line)
        elseif line:sub(1, 1) ~= "*" and line:sub(1, 5) ~= "Note:" and line ~= "" then
            table.insert(others, line)
        end
    end
    return sent, received, others
end

--- The last `Content-Type` among the response headers, lowercased.
---@param headers string[] `< ` lines
---@return string|nil
local function content_type(headers)
    local found
    for _, line in ipairs(headers) do
        local value = line:match("^< [Cc][Oo][Nn][Tt][Ee][Nn][Tt]%-[Tt][Yy][Pp][Ee]:%s*(.*)$")
        if value then
            found = value:lower()
        end
    end
    return found
end

--- The body to show and its language: JSON laid out (keeping the server's key
--- order), HTML as it is, anything else as plain text.
---@param text string
---@param decoded any `vim.json.decode(text)`, or nil when it is not JSON
---@param headers string[] `< ` lines
---@return string[] lines, "json"|"html"|nil lang
local function body_view(text, decoded, headers)
    local lang
    if type(decoded) == "table" then
        lang = "json"
        text = json.format(text, "  ") or vim.json.encode(decoded, { indent = "  ", sort_keys = true })
    else
        local ctype = content_type(headers)
        if ctype and ctype:find("html", 1, true) then
            lang = "html"
        elseif not ctype then
            local start = text:match("^%s*(<[!%w]+)")
            if start and (start:lower() == "<!doctype" or start:lower() == "<html") then
                lang = "html"
            end
        end
    end
    return vim.split((text:gsub("\r\n", "\n")), "\n", { plain = true }), lang
end

--- Show `view` if it is still the last request: a slow earlier one must not
--- replace a newer one. Nothing is shown when no UI registered the hook.
---@param view ResponseView
---@param reveal boolean Bring the response buffer on screen; false when only its response arrived
local function show_view(view, reveal)
    if view == last_view and state.hooks.show_response then
        state.hooks.show_response(view, reveal)
    end
end

--- A copy of `request` with the headers a pre-request script set: each replaces
--- the enabled headers of its name (case-insensitive), or else is added.
---@param request PostmanRequest|string
---@param headers { key: string, value: string }[]
---@return PostmanRequest|string
local function with_headers(request, headers)
    if #headers == 0 then
        return request
    end
    -- A bare URL string is a GET request
    request = type(request) == "table" and vim.deepcopy(request) or { method = "GET", url = { raw = request } }
    local list = request.header or {}
    for _, header in ipairs(headers) do
        local name = header.key:lower()
        local replaced = false
        list = vim.tbl_filter(function(existing)
            if existing.disabled or existing.key:lower() ~= name then
                return true
            end
            -- The first one keeps its place, the others go
            if replaced then
                return false
            end
            existing.value = header.value
            replaced = true
            return true
        end, list)
        if not replaced then
            table.insert(list, { key = header.key, value = header.value })
        end
    end
    request.header = list
    return request
end

--- The headers of a WebSocket handshake, as `> ` lines below the request line.
---@param request PostmanRequest|string
---@return string[]
local function websocket_headers(request)
    return vim.tbl_map(function(header)
        return "> " .. header.key .. ": " .. header.value
    end, websocket.headers(request))
end

--- Fill `view` from curl's result and show it, then run the response handlers.
---@param view ResponseView
---@param result vim.SystemCompleted
---@param elapsed string
---@param body string|nil The body as sent
---@param scripts RequestScripts|nil
---@param sent PostmanRequest|string The request as sent, with the pre-request scripts' headers
local function on_result(view, result, elapsed, body, scripts, sent)
    local sent_headers, headers, others = split_verbose(result.stderr or "")
    view.request_headers = with_sent_body(sent_headers, body)
    view.response_headers = headers
    if result.code ~= 0 then
        view.status = "curl failed (exit " .. result.code .. ") " .. elapsed
        view.body = others
        show_view(view, false)
        return
    end
    local output = result.stdout or ""
    local text, status = output:match("^(.*)\n(%d+)$")
    text = text or output
    view.code = tonumber(status)
    view.status = "HTTP " .. (status or "?") .. " " .. elapsed

    local ok, decoded = pcall(vim.json.decode, text)
    if not ok then
        decoded = nil
    end
    view.body, view.body_lang = body_view(text, decoded, headers)
    show_view(view, false)

    if scripts and #scripts.test > 0 then
        handler.run(scripts.test, {
            status = tonumber(status),
            headers = handler.parse_headers(headers),
            cookies = handler.parse_cookies(headers),
            body = decoded ~= nil and decoded or text,
            text = text,
        }, handler_request(sent))
    end
end

--- Send a request with curl and show it in the response buffer: method and URL,
--- the request and response headers, then the body. The pre-request scripts
--- run first, so `{{key}}` gets the variables they set and the request the
--- headers they set (only for this send); after the response,
--- the response handlers set environment variables from it.
---@param request PostmanRequest|string
---@param scripts RequestScripts|nil See `scripts_for`
---@param node PostmanItem|nil The item the request comes from, so `run_last` can read it again
local function send_request(request, scripts, node)
    local sent = request
    if scripts and #scripts.prerequest > 0 then
        sent = with_headers(request, handler.run(scripts.prerequest, nil, handler_request(request)))
    end
    -- Only one connection at a time: a new request closes the open one
    websocket.close()
    local args, method, url, body = curl_args(sent)
    if method:upper() == "WEBSOCKET" then
        -- No response handlers and no timeout: the connection stays open until closed
        ---@type ResponseView
        local view = {
            request = request,
            scripts = scripts,
            node = node,
            request_line = method .. " " .. url,
            status = "Connecting...",
            request_headers = websocket_headers(sent),
            response_headers = {},
            body = {},
            websocket = true,
            messages = {},
            ws_state = "connecting",
        }
        last_view = view
        show_view(view, true)
        websocket.connect(view, sent, url, function(v)
            show_view(v, false)
        end)
        return
    end
    check_json_body(args, body)
    ---@type ResponseView
    local view = {
        request = request,
        scripts = scripts,
        node = node,
        request_line = method .. " " .. url,
        status = "Sending...",
        request_headers = {},
        response_headers = {},
        body = {},
    }
    last_view = view
    show_view(view, true)

    local started = vim.uv.hrtime()
    local function elapsed()
        return string.format("%d ms", (vim.uv.hrtime() - started) / 1e6)
    end
    --- Show a request stopped by `cancel_last` or the timeout: no body and no
    --- response handlers
    local function show_stopped()
        view.status = (view.outcome == "timeout" and "Timed out after " or "Cancelled ") .. elapsed()
        show_view(view, false)
    end

    if vim.async then
        local async = vim.async
        -- Closing the task (cancel_last, or the timeout) stops curl
        view.job = async.run(function()
            local curl = async.run(function()
                return async.await(3, vim.system, args, { text = true })
            end)
            if config.timeout then
                return async.timeout(config.timeout, curl)
            end
            return async.await(curl)
        end)
        view.job:on_complete(vim.schedule_wrap(function(err, result)
            view.job = nil
            if err == "timeout" and view.outcome == nil then
                view.outcome = "timeout"
            elseif err == "closed" and view.outcome == nil then
                view.outcome = "cancelled"
            end
            if view.outcome then
                show_stopped()
            elseif err ~= nil then
                view.status = "Failed: " .. tostring(err)
                show_view(view, false)
            else
                on_result(view, result, elapsed(), body, scripts, sent)
            end
        end))
        return
    end

    -- vim.system kills curl after `timeout` and exits with code 124
    view.job = vim.system(args, { text = true, timeout = config.timeout }, vim.schedule_wrap(function(result)
        view.job = nil
        if not view.outcome and config.timeout and result.code == 124 then
            view.outcome = "timeout"
        end
        if view.outcome then
            local sent_headers = split_verbose(result.stderr or "")
            view.request_headers = with_sent_body(sent_headers, body)
            show_stopped()
            return
        end
        on_result(view, result, elapsed(), body, scripts, sent)
    end))
end

--- Show the last request and its response again, without sending it. If the
--- response is still on its way, it is shown when it arrives.
local function preview_last()
    if not last_view then
        vim.notify("http-nvim: no request sent yet")
        return
    end
    show_view(last_view, true)
end

--- Send the last request again, with the current environment values. The request
--- is read again from its item: its edit buffer as it is now, saved or not, or
--- else the item as saved. A request with no item is sent as it was.
local function run_last()
    local view = last_view
    if not view then
        vim.notify("http-nvim: no request sent yet")
        return
    end
    local node = view.node
    if not node or not node.request then
        send_request(view.request, view.scripts)
        return
    end
    local bufnr = state.edit_bufs[node]
    if bufnr and vim.api.nvim_buf_is_loaded(bufnr) then
        local request, err, _, script, pre_script = jetbrains.from_lines(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false),
            node.request)
        if not request then
            vim.notify("http-nvim: " .. err, vim.log.levels.ERROR)
            return
        end
        send_request(request, scripts_for(node, { prerequest = pre_script, test = script }), node)
        return
    end
    send_request(node.request, scripts_for(node), node)
end

--- Stop the last request's curl process while it waits for its response, or
--- close its WebSocket connection.
local function cancel_last()
    local view = last_view
    if view and view.websocket then
        if not websocket.is_open(view) then
            vim.notify("http-nvim: the WebSocket connection is closed")
            return
        end
        websocket.close()
        return
    end
    if not view or not view.job then
        vim.notify("http-nvim: no request running")
        return
    end
    view.outcome = "cancelled"
    if vim.async then
        view.job:close() ---@diagnostic disable-line: missing-parameter
    else
        view.job:kill(15)
    end
end

--- Send a message on the open WebSocket connection, `{{key}}` filled in.
---@param text string
---@return boolean sent
local function send_message(text)
    return websocket.send(text, function(view)
        show_view(view, false)
    end)
end

return {
    cancel_last = cancel_last,
    send_message = send_message,
    send_request = send_request,
    scripts_for = scripts_for,
    preview_last = preview_last,
    run_last = run_last,
}
