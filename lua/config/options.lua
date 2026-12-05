vim.g.mapleader = " "
vim.g.maplocalleader = " "

vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

local opt = vim.opt

opt.number = true
opt.relativenumber = false
opt.mouse = "a"
opt.clipboard = "unnamedplus"
opt.termguicolors = true

opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.smartindent = true

opt.ignorecase = true
opt.smartcase = true

opt.wrap = false
opt.scrolloff = 0
opt.sidescrolloff = 0
opt.startofline = false
opt.signcolumn = "yes"
opt.cursorline = true
opt.splitright = true
opt.splitbelow = true
opt.updatetime = 250
opt.undofile = true

opt.foldenable = true
opt.foldlevel = 99
opt.foldlevelstart = 99
opt.foldcolumn = "0"
opt.foldtext = ""
opt.fillchars:append({
  foldopen = vim.fn.nr2char(0x25be),
  foldclose = vim.fn.nr2char(0x25b8),
  foldinner = vim.fn.nr2char(0x25be),
  foldsep = " ",
  fold = " ",
  stl = " ",
  stlnc = " ",
})
