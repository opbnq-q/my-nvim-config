local function is_editor_win(win)
  if not vim.api.nvim_win_is_valid(win) then
    return false
  end
  if vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  if vim.wo[win].winfixbuf then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  local bt = vim.bo[buf].buftype
  local ft = vim.bo[buf].filetype
  return bt == "" or ft == "image_nvim"
end

local function focus_editor_win()
  local cur = vim.api.nvim_get_current_win()
  if is_editor_win(cur) then
    return cur
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_editor_win(win) then
      vim.api.nvim_set_current_win(win)
      return win
    end
  end
  vim.cmd("topleft split")
  local win = vim.api.nvim_get_current_win()
  vim.wo[win].winfixbuf = false
  return win
end

return {
  {
    "akinsho/bufferline.nvim",
    version = "*",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    event = "VeryLazy",
    keys = {
      {
        "<S-h>",
        function()
          focus_editor_win()
          vim.cmd("BufferLineCyclePrev")
        end,
        desc = "Prev buffer",
      },
      {
        "<S-l>",
        function()
          focus_editor_win()
          vim.cmd("BufferLineCycleNext")
        end,
        desc = "Next buffer",
      },
      {
        "<Tab>",
        function()
          focus_editor_win()
          vim.cmd("BufferLineCycleNext")
        end,
        desc = "Next buffer",
      },
      {
        "<S-Tab>",
        function()
          focus_editor_win()
          vim.cmd("BufferLineCyclePrev")
        end,
        desc = "Prev buffer",
      },
    },
    opts = {
      options = {
        left_mouse_command = function(bufnum)
          vim.schedule(function()
            focus_editor_win()
            if vim.api.nvim_buf_is_valid(bufnum) then
              vim.api.nvim_set_current_buf(bufnum)
            end
          end)
        end,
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
