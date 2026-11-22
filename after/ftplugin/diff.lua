local buf = vim.api.nvim_get_current_buf()
local ns = vim.api.nvim_create_namespace("diff_background")

local function highlight()
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    -- Count both sides of a hunk. Inside it, "--- comment" is a deletion; outside, "--- file" is a header.
    local remaining = 0
    for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        local prefix = line:sub(1, 1)
        if prefix == "@" then
            local old, new = line:match("^@@ %-%d+,?(%d*) %+%d+,?(%d*) @@")
            remaining = old and (tonumber(old) or 1) + (tonumber(new) or 1) or 0
        elseif remaining > 0 then
            if prefix == "+" or prefix == "-" then
                vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, {
                    line_hl_group = prefix == "+" and "DiffAdd" or "DiffDelete",
                })
                remaining = remaining - 1
            elseif prefix == " " or line == "" then
                remaining = remaining - 2
            end
        end
    end
end

highlight()
local autocmd = vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufReadPost" }, {
    buffer = buf,
    callback = highlight,
})
vim.b.undo_ftplugin = vim.b.undo_ftplugin .. (" | call nvim_del_autocmd(%d) | call nvim_buf_clear_namespace(0, %d, 0, -1)"):format(autocmd, ns)
