-- Remote mode: each Neovim takes the first free port in this range, so several
-- Neovims can preview at the same time. The SSH tunnel needs one LocalForward
-- line per port (see ~/.work_dotfiles/apps/ssh/ypc-tunnel/ssh_config.snippet).
local MKDP_PORT_FIRST, MKDP_PORT_LAST = 8765, 8774

local function port_is_free(port)
    local uv = vim.uv or vim.loop
    local tcp = uv.new_tcp()
    -- libuv reports "address in use" at listen, not at bind, so call both.
    local ok = tcp:bind('127.0.0.1', port) == 0 and tcp:listen(1, function() end) == 0
    tcp:close()
    return ok
end

local function pick_free_port()
    for port = MKDP_PORT_FIRST, MKDP_PORT_LAST do
        if port_is_free(port) then
            return tostring(port)
        end
    end
    vim.notify(
        ("Markdown preview: no free port in %d-%d"):format(MKDP_PORT_FIRST, MKDP_PORT_LAST),
        vim.log.levels.ERROR)
    return tostring(MKDP_PORT_FIRST)
end

-- Remote = this Neovim runs on a server and you read the preview on another machine.
-- The environment variable is not enough: a Neovim started by a long-running parent
-- (herdr, an editor spawned by Claude Code) keeps an old environment without it.
-- So also read ~/.zshrc.local (exists only on the server, not in git).
local function zshrc_local_says_remote()
    local f = io.open(vim.fn.expand('~/.zshrc.local'), 'r')
    if not f then return false end
    local text = f:read('*a')
    f:close()
    return text:match('\n?%s*export%s+MKDP_REMOTE=1') ~= nil
end

local function is_remote()
    return (vim.env.MKDP_REMOTE or vim.env.SSH_CONNECTION or vim.env.SSH_TTY
        or zshrc_local_says_remote()) and true or false
end

local function start_preview()
    -- Pick the port again right before the start. Another Neovim may have
    -- taken the one we chose when the plugin loaded.
    -- (If our own server already runs, the plugin reuses it and ignores the port.)
    if is_remote() then
        vim.g.mkdp_port = pick_free_port()
    end
    vim.cmd("MarkdownPreview")
end

return {
    {
        "iamcco/markdown-preview.nvim",
        cmd = { "MarkdownPreviewToggle", "MarkdownPreview", "MarkdownPreviewStop" },
        ft = { "markdown" },
        keys = {
            { "<leader>mp", start_preview, mode = "n" },
        },
        build = "cd app && npm install",
        config = function()
            local browsers = {
                '/usr/bin/google-chrome',
                '/usr/bin/google-chrome-stable',
                '/usr/local/bin/firefox',
                '/usr/bin/firefox',
            }
            vim.g.mkdp_browser = ''
            for _, browser in ipairs(browsers) do
                if vim.fn.executable(browser) == 1 then
                    vim.g.mkdp_browser = browser
                    break
                end
            end
            -- On a remote server (SSH session): do not open a browser there.
            -- Use a port from a small fixed range, so the SSH tunnel (LocalForward)
            -- can cover it. The server stays bound to 127.0.0.1, so only the tunnel
            -- can reach it.
            -- MKDP_REMOTE is set in ~/.zshrc.local on the server. SSH_* alone is not
            -- enough: a multiplexer service (herdr) does not have them in its panes.
            local remote = is_remote()
            if remote then
                vim.g.mkdp_browser = 'echo'
                vim.g.mkdp_port = pick_free_port()
                vim.g.mkdp_open_to_the_world = 0
                vim.g.mkdp_host = '127.0.0.1'
            end
            -- Called by the plugin each time a preview starts (key or command).
            -- Prints a message, then opens the browser (only on the local machine).
            local local_browser = vim.g.mkdp_browser
            _G.MkdpOnOpen = function(url)
                if remote then
                    -- Copy the URL to the clipboard (OSC 52, set up in settings.lua),
                    -- so it reaches your laptop's clipboard over SSH.
                    local copied = pcall(vim.fn.setreg, '+', url)
                    vim.notify(
                        "Markdown preview started: open " .. url .. " on your laptop (SSH tunnel needed)"
                        .. (copied and " [URL copied]" or ""),
                        vim.log.levels.INFO)
                    return
                end
                vim.notify("Markdown preview started: " .. url, vim.log.levels.INFO)
                if local_browser ~= '' then
                    vim.fn.jobstart({ local_browser, url }, { detach = true })
                else
                    vim.ui.open(url)
                end
            end
            vim.cmd([[
                function! MkdpOnOpen(url)
                    call v:lua.MkdpOnOpen(a:url)
                endfunction
            ]])
            vim.g.mkdp_browserfunc = 'MkdpOnOpen'
            -- Custom dark theme (files in nvim/mkdp/). They replace the plugin's own CSS.
            local css_dir = vim.fn.stdpath('config') .. '/mkdp/'
            vim.g.mkdp_markdown_css = css_dir .. 'markdown-dark.css'
            vim.g.mkdp_highlight_css = css_dir .. 'highlight-dark.css'
            -- Show a single newline in the source as a line break in the preview
            -- (plain Markdown joins those lines into one paragraph).
            local preview_options = vim.g.mkdp_preview_options
            preview_options.mkit = vim.tbl_extend('force', preview_options.mkit or {}, { breaks = true })
            vim.g.mkdp_preview_options = preview_options
            vim.g.mkdp_auto_start = 0
            vim.g.mkdp_auto_close = 1
            -- Our browserfunc prints the URL, so the plugin's own echo is not needed
            vim.g.mkdp_echo_preview_url = 0
            -- Show when the file was last saved, in the browser tab title.
            -- The plugin reads g:mkdp_page_title again on each refresh, so we set it
            -- from the current buffer's file time when we enter it and after a save.
            local function set_title_with_save_time(args)
                local mtime = vim.fn.getftime(vim.api.nvim_buf_get_name(args.buf))
                local saved = mtime > 0 and (' · saved ' .. os.date('%d %b %H:%M', mtime)) or ' · not saved'
                vim.g.mkdp_page_title = '「${name}」' .. saved
            end
            local title_group = vim.api.nvim_create_augroup('MkdpSaveTimeTitle', { clear = true })
            vim.api.nvim_create_autocmd({ 'BufEnter', 'BufWritePost' }, {
                group = title_group,
                pattern = { '*.md', '*.markdown' },
                callback = function(args)
                    set_title_with_save_time(args)
                    -- Refresh now, so the new time shows without moving the cursor.
                    if args.event == 'BufWritePost' then
                        pcall(vim.fn['mkdp#rpc#preview_refresh'])
                    end
                end,
            })
            set_title_with_save_time({ buf = vim.api.nvim_get_current_buf() })
            -- Optional: enable plugin debug log (set before opening a markdown buffer / running command)
            -- vim.env.NVIM_MKDP_LOG_FILE = vim.fn.expand("~") .. "/mkdp-log.log"
            -- vim.env.NVIM_MKDP_LOG_LEVEL = "debug"
        end,
    },
    {
        'tigion/nvim-asciidoc-preview',
        ft = { 'asciidoc' },
        keys = {
            { "<leader>ap", "<cmd>AsciiDocPreview<CR>",       mode = "n" },
            { "<leader>as", "<cmd>AsciiDocPreviewStop<CR>",   mode = "n" },
            { "<leader>ao", "<cmd>AsciiDocPreviewOpen<CR>",   mode = "n" },
            { "<leader>an", "<cmd>AsciiDocPreviewNotify<CR>", mode = "n" },
        },
        -- opts = {},
    },
    {
        "nvim-treesitter/nvim-treesitter",
        lazy = false,

        -- ... All other options.
    },
    {
        "noisesfromspace/touchup.nvim",
        ft = "markdown",
        dependencies = {
            "nvim-treesitter/nvim-treesitter",
        },
        opts = {},
    },
    {
        "preservim/vim-markdown",
        ft = "markdown",
        dependencies = { "godlygeek/tabular" },
        init = function()
            -- We use treesitter for folding elsewhere; don't let this plugin fold too.
            vim.g.vim_markdown_folding_disabled = 1
            vim.g.vim_markdown_no_default_key_mappings = 0
        end,
    },
}
