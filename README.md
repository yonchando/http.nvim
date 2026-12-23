# http.nvim

Keep your API requests in Postman collections and browse, edit and send them without leaving Neovim.

- Browse a collection's folders and requests in a side panel, each request with its URL
- Edit a request as a `.http` file (JetBrains HTTP Client format) and save it back to the collection
- Keep environment variables per collection and use them in requests as `{{key}}`
- Send a request with curl and see it in a response buffer in the main window: method and URL, request headers with the body as sent, response headers, then the body, highlighted as JSON or HTML (and a warning when a JSON body you send doesn't parse)
- Open WebSocket connections (`WEBSOCKET ws://...`), send messages written in the request or typed afterwards, and watch the messages come in

> [!CAUTION]
> **Breaking changes.** This is a rewrite. Requests now live in Postman collections browsed from a panel, instead of being run from any `.http` file. The `:HttpRun`, `:HttpResult`, `:HttpRerun`, `:HttpClose` and `:HttpHistory` commands are gone, and so are `http.last_result` and the old keymaps.
>
> To keep the old version, pin the `v0.1.0` branch:
>
> ```lua
> -- lazy.nvim
> { "yonchando/http.nvim", branch = "v0.1.0" }
>
> -- vim.pack
> vim.pack.add({ { src = "https://github.com/yonchando/http.nvim", version = "v0.1.0" } })
> ```

> [!IMPORTANT]
> **`main` requires Neovim 0.13 or later.** On an older Neovim, use release [`v0.2.1`](https://github.com/yonchando/http.nvim/releases/tag/v0.2.1):
>
> ```lua
> -- lazy.nvim
> { "yonchando/http.nvim", tag = "v0.2.1", dependencies = { "MunifTanjim/nui.nvim" } }
>
> -- vim.pack (Neovim 0.12)
> vim.pack.add({
>     "https://github.com/MunifTanjim/nui.nvim",
>     { src = "https://github.com/yonchando/http.nvim", version = "v0.2.1" },
> })
> ```

## Requirements

- Neovim 0.13+ with the tree-sitter `http` parser (`:TSInstall http`)
- [nui.nvim](https://github.com/MunifTanjim/nui.nvim)
- curl (`sudo apt install -y curl`)
- [websocat](https://github.com/vi/websocat), only for WebSocket requests

## Installation

### lazy.nvim

```lua
return {
    "yonchando/http.nvim",
    dependencies = { "MunifTanjim/nui.nvim" },
    config = function()
        require("http-nvim").setup()
    end,
}
```

### vim.pack

```lua
vim.pack.add({
    "https://github.com/MunifTanjim/nui.nvim",
    "https://github.com/yonchando/http.nvim",
})
require("http-nvim").setup()
```

## Configuration

All options are optional; these are the defaults:

```lua
require("http-nvim").setup({
    -- Folder holding one folder per collection
    collection_dir = vim.fn.stdpath("data") .. "/http-nvim/collections",
    -- Completion in request edit buffers from a built-in language server, or false.
    -- autotrigger opens Neovim's own completion menu while typing; leave it off
    -- with a completion plugin (blink.cmp, nvim-cmp), which picks the server up itself.
    lsp = { autotrigger = false },
    -- Format the JSON body (one key per line, by 'shiftwidth') when an edit buffer is saved
    format_on_save = true,
    -- Stop a request still running after this many ms ("Timed out"), or false for none.
    -- Requests run in a vim.async task, closed on cancel or timeout.
    timeout = false,
    -- Where the panel opens ("left", "right", "top" or "bottom") and its width
    -- (or height): a number of columns, or a percentage like "30%"
    panel = { position = "right", size = 65 },
})
```

Each collection is a folder in `collection_dir` holding:

- `collection.json`: a Postman v2.1 collection, which Postman can import
- `env.json`: a Postman environment with its variables

Each collection also gets a `cookie` file, its curl cookie jar: cookies set by responses are saved there and sent with its next requests. Manage it with the `:HttpCookies*` commands.

Both can be imported into Postman, and Postman exports (a collection, and an environment saved as `env.json`) work here too.

## Usage

1. `:Http create my-api` to create a collection
2. `:Http` to open the panel (it asks which collection to use), then `a` to add a request
3. Fill in the request and save it with `:w`
4. `<CR>` in the request, or on it in the panel, to send it

A request in the edit buffer looks like this:

```http
### create post
POST {{url}}/api/posts
Accept: application/json
Content-Type: application/json

{
    "title": "foo",
    "description": "bar"
}
```

A request can end with a response handler that sets environment variables from the response, saved to `env.json` after each send (see `:h http-nvim-response-handler` for the supported values):

```http
### login
POST {{url}}/login
Content-Type: application/json

{ "user": "me" }

> {%
  client.global.set("token", response.body.data.token)
  client.global.set("auth", "Bearer " + response.body.data.token)
%}
```

A pre-request script, `< {% %}` after the `### name` line, runs before the request is sent, so the request can use the variables it sets. It can't read `response.*`, but it can set headers of the request with `request.headers.set("Name", value)` (replacing a header of that name, like Postman's `pm.request.headers.upsert()`, only for this send), and use `client.global.get("key")` and the dynamic variables, which response handlers can use too:

```http
### create order
< {%
  client.global.set("order_id", $uuid)
  request.headers.set("X-XSRF-TOKEN", client.global.get("xsrf"))
%}
POST {{url}}/orders
Idempotency-Key: {{order_id}}
```

`console.log(value, ...)` shows values with `vim.notify`, in either kind of script (objects as JSON). `request` is the request as sent (`method`, `url`, `headers`, `body`, with `{{key}}` replaced), and in a response handler `response` is the whole response (`status`, `headers`, `cookies`, `body`):

```http
> {%
  console.log(request.url, response.status)
  console.log(response.body.data)
%}
```

Dynamic variables make a new value each time, in a script (`$random.email`) or anywhere in a request (`{{$random.email}}`). They follow the JetBrains names and are built in, with nothing to install: `$uuid`, `$timestamp`, `$isoTimestamp`, `$randomInt`, `$random.uuid`, `$random.integer(from, to)`, `$random.float(from, to)`, `$random.alphabetic(length)`, `$random.alphanumeric(length)`, `$random.hexadecimal(length)` and `$random.email`. See `:h http-nvim-dynamic`.

The collection and each folder can have both kinds of script too, run around every request inside them, like Postman's collection and folder scripts. Press `E` on a folder in the panel, or on the "Collection scripts" line, to edit them. When sending, the pre-request scripts run from the collection's, then each folder's, down to the request's own, and after the response the handlers run in the same order. See `:h http-nvim-scripts`.

In an edit buffer, a built-in language server completes `{{key}}` with the environment variables, the method, header names and common values, cookie names from the collection's jar (in a `Cookie:` header and in `response.cookiesByName("")`), the script API inside `< {% %}` and `> {% %}`, and variable names in `client.global.get("")`. `K` on a `{{key}}` shows its value (masked when secret), or that it is disabled or not set. A completion plugin shows it like any LSP source; without one, use `<C-x><C-o>` or set `lsp = { autotrigger = true }`.

The language server also checks a JSON body as you type (a trailing comma, an unquoted key, a missing `,`; warnings for comments and duplicate keys) and formats it with `vim.lsp.buf.format()` or your format-on-save, keeping the key order and comments. `{{key}}` counts as a value even outside quotes (`"id": {{id}}`).

Press `e` on the environment variables in the panel to edit them as `KEY=value` lines, like a `.env` file. `# KEY=value` is a disabled variable, which `{{key}}` doesn't use. `KEY=value # secret` marks a secret variable (Postman type `secret`), whose value the panel shows as `********`.

### WebSocket requests

A `WEBSOCKET` request opens a connection (with [websocat](https://github.com/vi/websocat)) and sends the messages in its body, separated by `===` lines. `=== wait-for-server` waits for a message from the server before sending the next one; repeat it to wait for more. `//` lines are comments, and `Content-Type` only tells how to highlight the messages (it isn't sent):

```http
### chat
WEBSOCKET ws://localhost:8080/ws
Authorization: Bearer {{token}}
Content-Type: application/json

{ "type": "subscribe", "channel": "orders" }
=== wait-for-server
// sent once the server answered
{ "type": "ping" }
```

In the edit buffer each message is highlighted on its own (as JSON when `Content-Type` says so, or when it starts with `{` or `[`), with `===` as `httpNvimWsSeparator` (links to `Delimiter`), `wait-for-server` as `httpNvimWsKeyword` (links to `Keyword`) and `//` lines as `Comment`.

The response buffer shows the messages as they come and go: `>>` sent, `<<` received, each with its time, JSON laid out. Press `i` there to write another message in a small window below it, then `<CR>` (in normal mode) to send it. `<C-c>` closes the connection, and sending another request closes it too. Pre-request scripts run as usual; response handlers, the cookie jar and `timeout` don't apply.

### Commands

| Command | Description |
|---|---|
| `:Http` | Choose a collection and open it in the panel |
| `:Http create {name}` | Create a collection |
| `:HttpCookies` | Show the collection's cookies in a floating window, values masked (`abc1…`) |
| `:HttpCookiesClear` | Delete the collection's cookie jar, like logging out of everything |
| `:HttpCookiesDelete {name}` | Remove one cookie |
| `:HttpCookiesEdit` | Open the cookie jar file in a buffer |

### Keymaps

The plugin maps no global keys. Map the functions you use yourself:

```lua
local http = require("http-nvim")
vim.keymap.set("n", "<leader>ho", http.open, { desc = "http-nvim: open the panel" })
vim.keymap.set("n", "<leader>hrr", http.send, { desc = "http-nvim: send the request" })
vim.keymap.set("n", "<leader>hrp", http.preview_last, { desc = "http-nvim: show the last response" })
vim.keymap.set("n", "<leader>hre", http.run_last, { desc = "http-nvim: send the last request again" })
```

| Function | Description |
|---|---|
| `open()` | Open the collection panel (asks for a collection the first time) |
| `pick()` | Choose a collection and open it |
| `send()` | Send the request: the edit buffer as it is now, or the request under the cursor in the panel |
| `preview_last()` | Show the last response again |
| `run_last()` | Send the last request again |
| `cancel_last()` | Cancel the running request (its response handlers don't run), or close the WebSocket connection |

The keys inside the plugin's buffers are fixed:

| Key | Where | Description |
|---|---|---|
| `<CR>` | panel | Expand or collapse a folder, send a request |
| `=` | panel | Expand or collapse a folder |
| `?` | panel | Show the keys in a floating window |
| `g?` | panel | Open the help |
| `e` | panel | Edit a request, the variables or the collection's scripts |
| `E` | panel | Edit the scripts of the collection or folder |
| `r` | panel | Rename a request or folder |
| `a` | panel | Add a request or folder (`a/b/name` also creates the folders) |
| `D` | panel | Delete a request or folder |
| `x` / `c` / `p` | panel | Move or duplicate a request or folder |
| `<Esc>` | panel | Cancel a cut or copy |
| `]m` / `[m` | panel | Move among its siblings |
| `u` | panel | Undo the last delete |
| `q` | panel | Close the panel |
| `<CR>` | request edit buffer | Send the request |
| `?` | request edit and scripts buffers | Show the script API and dynamic variables |
| `q` | response buffer | Back to the buffer shown before it |
| `<C-c>` | response buffer | Cancel the running request, or close the WebSocket connection |
| `i` | response buffer | Write a message to send on the WebSocket connection |
| `<CR>` | WebSocket message window | Send the message |
| `q` | WebSocket message window | Close it |

See `:help http-nvim` for details.

## Roadmap

- [x] List collections and environments from Postman
- [x] Add new requests and folders
- [x] Send a request and show the result
- [x] Read the response in `.http` and set environment variables from it
- [x] Support cookie sessions
- [x] Support WebSocket requests
