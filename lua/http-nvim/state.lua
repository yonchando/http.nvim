---@class StateHooks
---@field render fun()|nil Redraw the panel (set by `ui/panel.lua`)
---@field close_bufs (fun(): boolean, string|nil)|nil Close every edit buffer, or name the modified one (set by `ui/edit.lua`)
---@field show_response fun(view: ResponseView, reveal: boolean)|nil Show a request and its response (set by `ui/response.lua`)

---@class State
---@field selected string|nil Name of the chosen collection, a folder in `collection_dir`
---@field collection_path string|nil `collection.json` of the selected collection
---@field env_path string|nil `env.json` of the selected collection
---@field cookie_path string|nil `cookie` of the selected collection: curl's cookie jar
---@field split NuiSplit|nil
---@field collection PostmanCollection|nil The loaded collection, written back to `collection_path` on save
---@field items PostmanItem[]|nil Top-level items of the loaded collection
---@field env EnvVar[] Environment variables loaded from `env_path`, in file order
---@field env_file table The whole decoded environment file, written back with new `values` on save
---@field env_buf integer|nil Edit buffer of the environment variables, opened with `e`
---@field line_env table<integer, string> Lines of the environment section: the variable name, or "" for the heading
---@field expanded table<PostmanItem, boolean>
---@field line_nodes table<integer, PostmanItem>
---@field line_paths table<integer, string> Slash-separated item names, e.g. `auth/login`
---@field deleted DeletedItem[] Deleted folders and requests, most recent last, for `u`
---@field edit_bufs table<PostmanItem, integer> Edit buffer of each request opened with `e`
---@field line_scripts table<integer, boolean> The line of the collection's scripts
---@field hooks StateHooks UI callbacks, registered by the UI modules when they load, so lower layers never require them
local state = {
    selected = nil,
    collection_path = nil,
    env_path = nil,
    cookie_path = nil,
    split = nil,
    collection = nil,
    items = nil,
    env = {},
    env_file = {},
    env_buf = nil,
    line_env = {},
    expanded = {},
    line_nodes = {},
    line_paths = {},
    edit_bufs = {},
    line_scripts = {},
    deleted = {},
    hooks = {},
}

return state
