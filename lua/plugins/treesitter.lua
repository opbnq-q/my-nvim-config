return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      require("nvim-treesitter").install({
        "c",
        "cpp",
        "lua",
        "vim",
        "vimdoc",
        "python",
        "javascript",
        "typescript",
        "tsx",
        "vue",
        "html",
        "css",
        "scss",
        "json",
        "markdown",
        "markdown_inline",
        "cmake",
        "latex",
        "bibtex",
      })
    end,
  },
}
