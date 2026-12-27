local M = {}

local severities = { "error", "warn", "info", "hint" }
local filter = { severity = severities }

local function configure()
    vim.diagnostic.config({ signs = filter, underline = filter, virtual_text = filter })
end

local function toggle(cmd)
    local name = cmd.args:lower()
    local enabled = vim.diagnostic.is_enabled()
    local visible = enabled and vim.deepcopy(filter.severity) or {}
    if name == "" then
        visible = enabled and {} or severities
    elseif vim.list_contains(visible, name) then
        visible = vim.tbl_filter(function(s) return s ~= name end, visible)
    elseif vim.list_contains(severities, name) then
        table.insert(visible, name)
    else
        vim.notify("Expected one of " .. table.concat(severities, ", "), vim.log.levels.ERROR)
        return
    end

    if #visible == 0 then
        vim.diagnostic.enable(false)
    else
        filter = { severity = visible }
        configure()
        if not enabled then vim.diagnostic.enable(true) end
    end
    require("lualine").refresh()
end

function M.counts()
    local counts = vim.diagnostic.count(0, filter)
    local s = vim.diagnostic.severity
    return { error = counts[s.ERROR], warn = counts[s.WARN], info = counts[s.INFO], hint = counts[s.HINT] }
end

function M.setup()
    configure()
    vim.api.nvim_create_user_command("LspDiagnosticsToggle", toggle, {
        desc = "Toggle all diagnostics or one severity",
        nargs = "?",
        complete = function(prefix)
            return vim.tbl_filter(function(s) return vim.startswith(s, prefix:lower()) end, severities)
        end,
    })
end

return M
