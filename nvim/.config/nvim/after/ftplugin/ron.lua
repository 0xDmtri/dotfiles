vim.bo.commentstring = "// %s"
vim.bo.comments = "s1:/*,mb:*,ex:*/,://"
vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"

vim.wo[0][0].foldmethod = "expr"
vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.wo[0][0].foldlevel = 99

local undo = "setlocal commentstring< comments< indentexpr< foldmethod< foldexpr< foldlevel<"
vim.b.undo_ftplugin = vim.b.undo_ftplugin and vim.b.undo_ftplugin .. " | " .. undo or undo
