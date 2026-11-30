return {
  {
    "akinsho/bufferline.nvim",
    version = "*",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    event = "VeryLazy",
    keys = {
      { "<S-h>", "<cmd>BufferLineCyclePrev<cr>", desc = "Prev buffer" },
      { "<S-l>", "<cmd>BufferLineCycleNext<cr>", desc = "Next buffer" },
      { "<Tab>", "<cmd>BufferLineCycleNext<cr>", desc = "Next buffer" },
      { "<S-Tab>", "<cmd>BufferLineCyclePrev<cr>", desc = "Prev buffer" },
    },
    opts = {
      options = {
        close_command = function(bufnum)
          vim.schedule(function()
            _G._nvim_delete_buffer(bufnum)
          end)
        end,
        right_mouse_command = function(bufnum)
          vim.schedule(function()
            _G._nvim_delete_buffer(bufnum)
          end)
        end,
        custom_filter = function(buf_number)
          local name = vim.api.nvim_buf_get_name(buf_number)
          if name == "" and not vim.bo[buf_number].modified then
            return false
          end
          return true
        end,
        offsets = {
          {
            filetype = "neo-tree",
            text = "File Explorer",
            highlight = "Directory",
            text_align = "left",
          },
        },
      },
    },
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
