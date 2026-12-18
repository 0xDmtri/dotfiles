-- [[ Theme & UI ]]

return {
    {
        dir = vim.fn.expand("~/repos/elegy"),
        name = "elegy",
        lazy = false,
        priority = 1000,
        opts = {},
        config = function(plugin, opts)
            vim.opt.runtimepath:prepend(plugin.dir .. "/nvim")
            require("elegy").setup(opts)
            vim.cmd.colorscheme("elegy")
        end,
    },

    {
        "nvim-lualine/lualine.nvim",
        event = "VeryLazy",
        config = function()
            require("lualine").setup({
                options = {
                    theme = "auto",
                    icons_enabled = true,
                    component_separators = "|",
                    section_separators = "",
                    disabled_filetypes = { "lazy", "snacks_picker_list" },
                },
            })
        end,
    },
}
