
vim.opt.runtimepath:prepend(vim.fn.expand("~/.vim"))
vim.opt.runtimepath:append(vim.fn.expand("~/.vim/after"))
vim.o.packpath = vim.o.runtimepath
vim.cmd.source(vim.fn.expand("~/.vimrc"))
vim.o.termguicolors = false
-- Don't load the default `:Man` command, use the `vim-man` plugin instead
-- because it supports `<tab>` complection with `MANPATH`
vim.g.loaded_man = 1


vim.api.nvim_create_autocmd("FileType", {
  pattern = "rust",
  callback = function()
    local cmd = { "rust-analyzer" }
    local root_dir = vim.fn.getcwd()

    vim.lsp.start({
      name = "rust-analyzer",
      cmd = cmd,
      root_dir = root_dir,
      on_attach = function(_, bufnr)
        local opts = { buffer = bufnr, noremap = true, silent = true }
        vim.keymap.set("n", "gd", vim.lsp.buf.definition, opts)
        vim.keymap.set("n", "K", vim.lsp.buf.hover, opts)
        vim.keymap.set("n", "gr", vim.lsp.buf.references, opts)
      end,
      settings = {
        ["rust-analyzer"] = {
          cargo = { allFeatures = true },
          checkOnSave = true,
          check = { command = "clippy" },
        },
      },
    })
  end,
})
