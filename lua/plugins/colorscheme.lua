return {
  {
    "folke/tokyonight.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      transparent = true,
      styles = {
        sidebars = "transparent",
        floats = "transparent",
      },
      on_highlights = function(hl, c)
        hl.DiagnosticUnnecessary = { link = "Normal" }
        hl.NeoTreeFloatBorder = { fg = c.blue, bg = "NONE" }
        hl.NeoTreeFloatTitle = { fg = c.blue, bg = "NONE", bold = true }
        hl.NeoTreeTitleBar = { fg = c.blue, bg = "NONE", bold = true }
      end,
    },
    config = function(_, opts)
      require("tokyonight").setup(opts)
      vim.cmd.colorscheme("tokyonight-night")
    end,
  },
}
