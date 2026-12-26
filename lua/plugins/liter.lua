return {
    "didedoshka/liter.nvim",
    dev = true,
    dependencies = { "mfussenegger/nvim-dap" },
    config = function()
        local liter = require("liter")
        liter.setup({
            -- machine side of the `debug("gdb" or "lldb", ...)` primitive: the
            -- adapters (gdb with its arc quirks) live in plugins/dap.lua;
            -- .liter.lua files pick one and supply only program/args/cwd
            dap_templates = {
                gdb = {
                    type = "gdb",
                    request = "launch",
                },
                lldb = {
                    type = "lldb",
                    request = "launch",
                },
            },
        })

        liter.source.verbs.X = liter.close_all
        vim.keymap.set("n", "x", liter.layer, { desc = "liter (x)" })
    end,
}
