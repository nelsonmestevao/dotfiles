-------------------------------------------------------------------------------
--- # Base Configuration
-------------------------------------------------------------------------------

-- ## File Encodings

-- See https://stackoverflow.com/a/16507826.
-- The encoding displayed.
vim.opt.encoding = "utf-8"
-- The encoding written to file.
vim.opt.fileencoding = "utf-8"

-- ## Identation

vim.opt.tabstop = 4
vim.opt.softtabstop = 4
vim.opt.shiftwidth = 4

vim.opt.autoindent = true -- always set autoindenting on
vim.opt.copyindent = true -- copy the previous indentation on autoindenting

-- On visual mode indent with spaces.
vim.opt.expandtab = true

-- ## Whitespace

vim.opt.list = true
vim.opt.listchars = { tab = ">~", trail = "•", nbsp = "•" }

-- ## Spelling

-- This will make the default spell language to English.
vim.opt.spelllang = "en"

-- ## Split buffers

-- I think the original way of VIM split is not the natural way.
vim.opt.splitbelow = true
vim.opt.splitright = true

-- ## Folding

-- Open files unfolded. plugins.lua folds them by the syntax tree. A window
-- takes this value before nvim-treesitter loads, so it is set here.
vim.opt.foldlevelstart = 99

-- ## Searching
vim.opt.hlsearch = true -- highlights the term you search for

vim.opt.incsearch = true
vim.opt.ignorecase = true
vim.opt.smartcase = true -- when searching try to be smart about cases

-- ## Miscellaneous

-- Virtual lines to show diagnostics.
vim.diagnostic.config({
  virtual_lines = {
    -- Only show virtual line diagnostics for the current cursor line
    current_line = true,
  },
})

-- One border for every floating window: hover, signature help, the
-- completion docs and diagnostics. Without it they blend into the text.
vim.opt.winborder = "rounded"

-- When a file has been detected to have been changed from the outside, automatically read it again.
vim.opt.autoread = true

-- highlight cursor line underneath the cursor horizontally
vim.opt.cursorline = true

vim.opt.number = true
vim.opt.relativenumber = true

vim.opt.colorcolumn = "120"

vim.opt.clipboard = "unnamedplus"

-- ## Completion

-- Open the completion menu as you type. Language servers come first,
-- through 'omnifunc', then up to 5 words each from this buffer, other
-- windows and other buffers.
vim.opt.autocomplete = true
vim.opt.complete = "o,.^5,w^5,b^5"
-- 'autocomplete' ignores `menuone` and `noinsert`; they apply to <C-Space>.
-- Enter takes the first item when none is selected (see plugins.lua).
vim.opt.completeopt = "menuone,noinsert,popup,fuzzy"
