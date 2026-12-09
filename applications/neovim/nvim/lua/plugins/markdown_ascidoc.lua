return {
    {
        "iamcco/markdown-preview.nvim",
        cmd = { "MarkdownPreviewToggle", "MarkdownPreview", "MarkdownPreviewStop" },
        ft = { "markdown" },
        keys = {
            { "<leader>mp", "<cmd>MarkdownPreview<CR>", mode = "n" },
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
            -- Use a fixed port, so the SSH tunnel (LocalForward) always works.
            -- The server stays bound to 127.0.0.1, so only the tunnel can reach it.
            -- MKDP_REMOTE is set in ~/.zshrc.local on the server. SSH_* alone is not
            -- enough: a multiplexer service (herdr) does not have them in its panes.
            local remote = vim.env.MKDP_REMOTE or vim.env.SSH_CONNECTION or vim.env.SSH_TTY
            if remote then
                vim.g.mkdp_browser = 'echo'
                vim.g.mkdp_port = '8765'
                vim.g.mkdp_open_to_the_world = 0
                vim.g.mkdp_host = '127.0.0.1'
            end
            -- Called by the plugin each time a preview starts (key or command).
            -- Prints a message, then opens the browser (only on the local machine).
            local local_browser = vim.g.mkdp_browser
            _G.MkdpOnOpen = function(url)
                if remote then
                    vim.notify(
                        "Markdown preview started: open " .. url .. " on your laptop (SSH tunnel needed)",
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
            vim.g.mkdp_auto_start = 0
            vim.g.mkdp_auto_close = 1
            -- Our browserfunc prints the URL, so the plugin's own echo is not needed
            vim.g.mkdp_echo_preview_url = 0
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
