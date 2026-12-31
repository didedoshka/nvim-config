return
{
    -- fork of MironPascalCaseFan/debugmaster.nvim; dev=true picks the
    -- ~/p checkout when present, github clone otherwise
    "didedoshka/debugmaster.nvim",
    dev = true,
    dependencies = { "mfussenegger/nvim-dap", },
    config = function()
        local dm = require("debugmaster")
        local dap = require("dap")

        dm.cfg.keymaps = "gdb"

        dm.plugins.ui_auto_toggle.enabled = false

        -- Older checkouts expose only toggle. Pressing <bs> twice must keep debug mode on.
        local enable = dm.mode.enable or function()
            if not require("debugmaster.debug.mode").is_active() then
                dm.mode.toggle()
            end
        end

        -- No <bs>{key} one-shots: any mapping under <bs> would make a lone <bs>
        -- wait out timeoutlen before toggling. Sticky mode instead -- cheaper
        -- for a stepping run, one extra <Esc> for a drive-by command.
        -- Also in visual: selection happens outside the layer (v is nop'd
        -- inside it), the commands consuming it live inside as visual maps, so
        -- select -> <bs> -> p needs a visual toggle. The callback runs like
        -- <Cmd>, so the selection survives it.
        vim.keymap.set({ "n", "v" }, "<bs>", enable, { desc = "enable debug mode" })
        vim.keymap.set("n", "<Esc>", dm.mode.disable, { desc = "leave debug mode" })

        vim.fn.sign_define('DapBreakpoint',
            { text = '●', texthl = 'DapBreakpoint', linehl = 'DapBreakpointLine', numhl = 'DapBreakpoint' })
        vim.fn.sign_define('DapBreakpointCondition',
            { text = '◆', texthl = 'DapBreakpoint', linehl = 'DapBreakpointLine', numhl = 'DapBreakpoint' })
        vim.fn.sign_define('DapBreakpointRejected',
            { text = '○', texthl = 'DapBreakpoint', linehl = 'DapBreakpointLine', numhl = 'DapBreakpoint' })
        vim.fn.sign_define('DapLogPoint',
            { text = '≡', texthl = 'DapLogPoint', linehl = 'DapLogPoint', numhl = 'DapLogPoint' })
        vim.fn.sign_define('DapStopped',
            { text = '→', texthl = 'DapStopped', linehl = 'DapStoppedLine', numhl = 'DapStopped' })

        -- gdb >= 14 speaks DAP itself, so no separate adapter binary is needed.
        -- `ya gdb` cannot be that gdb: its patched 17.1 build segfaults as soon
        -- as a DAP session runs the inferior (measured with a plain launch, no
        -- core, arcadia printers disabled -- so it is the build, not the
        -- python). The system gdb works, and ~/.config/gdb/gdbinit sources the
        -- arcadia pretty-printers (devtools/gdb from the hot mount) into it.

        -- Arcadia records source paths under a /-S prefix, so gdb matches the
        -- editor's absolute paths only through a substitute-path rule -- and the
        -- rule has to exist before the breakpoints do. ~/.config/gdb/gdbinit
        -- installs one on the first objfile, which is already too late: nvim-dap
        -- sends setBreakpoints before the (deferred) launch/attach, so every
        -- breakpoint is created against a symbol-less gdb and goes pending, and
        -- nothing re-resolves a pending breakpoint when a rule appears later.
        -- Measured on a yt test binary: with the rule up front the same pending
        -- breakpoint binds the moment symbols arrive, without it it never does.
        local function arc_root()
            if vim.fn.executable("arc") == 0 then return end
            local out = vim.fn.system({ "arc", "root" })
            return vim.v.shell_error == 0 and vim.trim(out) or nil
        end

        dap.adapters["gdb"] = function(callback, _)
            -- ~/.config/gdb/gdbinit turns per-command timing on, which under
            -- DAP becomes a flood of output events in the console.
            local args = { "-q", "-ex", "maint set per-command time off" }
            -- gdb execs the inferior itself, not through $SHELL: fish starts
            -- threads before its exec, each a resume past the one continued
            -- event gdb suppresses per command -- spurious continued events
            -- at every launch. The args list below never wanted a shell anyway.
            vim.list_extend(args, { "-ex", "set startup-with-shell off" })
            -- Resolved per session, not cached: it follows nvim's cwd, and one
            -- mount's root is wrong for the next.
            local root = arc_root()
            if root then
                vim.list_extend(args, { "-ex", "set substitute-path /-S " .. root })
            end
            -- Upstream DAP attach takes only pid/target; this adds `core`.
            vim.list_extend(args, { "-ex", "source " .. vim.fn.stdpath("config") .. "/gdb/dap_core.py" })
            -- Uninitialised locals would otherwise hang the variables request.
            vim.list_extend(args, { "-ex", "source " .. vim.fn.stdpath("config") .. "/gdb/dap_guard.py" })
            -- stepIn reaches user callbacks through skipped library code
            -- (std::function, comparators) instead of stepping over them.
            vim.list_extend(args, { "-ex", "source " .. vim.fn.stdpath("config") .. "/gdb/dap_step.py" })
            -- A step cut short by a throw stops at the throw, then at each
            -- cleanup landing pad, then in the catch. Needs dap_step.py first.
            vim.list_extend(args, { "-ex", "source " .. vim.fn.stdpath("config") .. "/gdb/dap_exception.py" })
            vim.list_extend(args, { "--interpreter=dap" })
            -- Sourcing the arc printers (from gdbinit) blows dap's default 4s
            -- initialize budget, which triggers a scary "adapter didn't respond"
            -- warning.
            callback({
                type = "executable",
                command = "gdb",
                args = args,
                options = { initialize_timeout_sec = 60 },
            })
        end

        -- For my own projects: gdb's config above is arcadia's. llvm's lldb-dap
        -- (mise) has libc++'s formatters built in, and they track the libc++ of
        -- the same release -- lldb 22 already can't read libc++ 23's vector.
        dap.adapters["lldb"] = {
            type = "executable",
            command = "lldb-dap",
        }

        -- vim.ui.input, not vim.fn.input, so replacing vim.ui.input later
        -- replaces these prompts too. The stock implementation calls back
        -- synchronously, a buffer-backed one will not -- hence the status
        -- check: resuming a coroutine that never yielded is an error.
        local function input(label, default, kind)
            local co = coroutine.running()
            local value, returned = nil, false
            vim.ui.input({ prompt = label, default = default, completion = kind }, function(v)
                value, returned = v, true
                if coroutine.status(co) == "suspended" then
                    coroutine.resume(co, v)
                end
            end)
            if returned then
                return value
            end
            return coroutine.yield()
        end

        local function ask(label, default, kind)
            return function()
                return input(label, default, kind) or ""
            end
        end

        -- No shell runs between here and the inferior, so quotes in the input
        -- would reach argv literally -- strip them instead of honouring them.
        local function ask_args()
            local args = {}
            for word in (input("Args: ") or ""):gmatch("%S+") do
                table.insert(args, (word:gsub('["\']', "")))
            end
            return args
        end

        -- `--gtest_list_tests` prints suites at column 0 ending in a dot and
        -- their tests indented under them; both may carry a trailing
        -- `# comment` (type/value parameters).
        local function gtest_list(binary)
            local out = vim.fn.system({ binary, "--gtest_list_tests" })
            if vim.v.shell_error ~= 0 then
                vim.notify(out, vim.log.levels.ERROR)
                return {}
            end
            local tests, suite = {}, nil
            for line in vim.gsplit(out, "\n") do
                local name = vim.trim(line:gsub("#.*", ""))
                if name ~= "" then
                    if line:match("^%S") then
                        suite = name
                    elseif suite then
                        table.insert(tests, suite .. name)
                    end
                end
            end
            return tests
        end

        -- Resolved inside dap's coroutine, so fzf's callback can resume it.
        local function gtest_pick(tests)
            local co = coroutine.running()
            require("fzf-lua").fzf_exec(tests, {
                prompt = "gtest_filter> ",
                fzf_opts = { ["--multi"] = true },
                actions = {
                    default = function(selected)
                        coroutine.resume(co, selected)
                    end,
                },
            })
            return coroutine.yield()
        end

        -- The project path is liter: debug("gdb" or "lldb", ...) in a .liter.lua
        -- names the template registered in plugins/liter.lua. These configs are
        -- the fallback for projects without one -- they ask. The same four for
        -- each adapter; only the core dump's key differs.
        local function configs(adapter, core_key)
            return {
                {
                    name = adapter .. ": launch binary",
                    type = adapter,
                    request = "launch",
                    program = ask("Binary: ", vim.fn.getcwd() .. "/", "file"),
                    args = ask_args,
                    cwd = "${workspaceFolder}",
                },
                -- A callable config: dap calls it, in a coroutine, before resolving
                -- anything else, so the picker can be fed by the binary just asked
                -- for. Plain function fields could not -- dap expands them through
                -- vim.tbl_map, in no defined order.
                setmetatable({
                    name = adapter .. ": launch gtest",
                    type = adapter,
                    request = "launch",
                }, {
                    __call = function(self)
                        local binary = input("Binary: ", vim.fn.getcwd() .. "/", "file")
                        local tests = binary and #binary > 0 and gtest_list(binary) or {}
                        local selected = #tests > 0 and gtest_pick(tests) or nil
                        if not selected or #selected == 0 then
                            return vim.tbl_extend("force", self, { program = dap.ABORT })
                        end
                        return vim.tbl_extend("force", self, {
                            program = binary,
                            args = { "--gtest_filter=" .. table.concat(selected, ":") },
                            -- Test binaries resolve data relative to themselves.
                            cwd = vim.fn.fnamemodify(binary, ":h"),
                        })
                    end,
                }),
                {
                    name = adapter .. ": open core",
                    type = adapter,
                    request = "attach",
                    program = ask("Binary: ", vim.fn.getcwd() .. "/", "file"),
                    [core_key] = ask("Core: ", vim.fn.getcwd() .. "/", "file"),
                },
                {
                    name = adapter .. ": attach pid",
                    type = adapter,
                    request = "attach",
                    pid = function()
                        return tonumber(input("PID: "))
                    end,
                },
            }
        end
        dap.configurations["cpp"] = vim.list_extend(configs("gdb", "core"), configs("lldb", "coreFile"))
        dap.configurations["c"] = dap.configurations["cpp"]
    end
}
