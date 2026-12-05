return {
  {
    "nvim-tree/nvim-web-devicons",
    lazy = false,
  },
  {
    "nvim-neo-tree/neo-tree.nvim",
    branch = "v3.x",
    lazy = false,
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-tree/nvim-web-devicons",
      "MunifTanjim/nui.nvim",
    },
    keys = {
      { "<leader>e", "<cmd>Neotree toggle<cr>", desc = "Toggle file tree" },
      { "<leader>bl", "<cmd>Neotree toggle buffers right<cr>", desc = "Toggle buffers" },
    },
    opts = {
      close_if_last_window = false,
      popup_border_style = "rounded",
      filesystem = {
        filtered_items = {
          visible = true,
          hide_dotfiles = false,
          hide_gitignored = false,
          hide_hidden = false,
        },
        follow_current_file = { enabled = true },
        hijack_netrw_behavior = "open_default",
        use_libuv_file_watcher = true,
        window = {
          mappings = {
            ["%"] = {
              "add",
              config = {
                show_path = "relative",
              },
            },
            ["d"] = {
              "add_directory",
              config = {
                show_path = "relative",
              },
            },
            ["D"] = "delete",
            ["R"] = "rename",
          },
        },
      },
      buffers = {
        follow_current_file = { enabled = true },
      },
      window = {
        width = 30,
      },
    },
  },
}
