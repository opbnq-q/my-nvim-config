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
        hl.NeoTreeMessage = { fg = c.fg_dark, italic = true }
        hl.NeoTreeDimText = { fg = c.dark5 }
        hl.NeoTreeDotfile = { fg = c.dark5 }
        hl.NeoTreeHiddenByName = { fg = c.dark5 }
        hl.NeoTreeGitIgnored = { fg = c.dark5 }
        hl.NeoTreeIgnored = { fg = c.dark5 }
        hl.NeoTreeFileStats = { fg = c.dark5 }
        hl.NeoTreeFileStatsHeader = { fg = c.blue, bold = true, italic = true }
        hl.NeoTreeFadeText1 = { fg = c.dark5 }
        hl.NeoTreeFadeText2 = { fg = c.comment }
      end,
    },
    config = function(_, opts)
      require("tokyonight").setup(opts)
      vim.cmd.colorscheme("tokyonight-night")
    end,
  },
}
