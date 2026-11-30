local M = {}

local DEFAULT_REPO = "https://github.com/opbnq-q/my-nvim-config"

local function get_repo_url()
  local config_dir = vim.fn.stdpath("config")
  local out = vim.fn.system({ "git", "-C", config_dir, "remote", "get-url", "origin" })
  if vim.v.shell_error == 0 then
    local url = vim.trim(out)
    if url ~= "" then
      return url
    end
  end
  return DEFAULT_REPO
end

function M.run()
  local repo_url = get_repo_url()
  local choice = vim.fn.confirm(
    "Clone " .. repo_url .. " and reinstall config?",
    "&Yes\n&No",
    1
  )
  if choice ~= 1 then
    return
  end

  local target = vim.fn.stdpath("config")
  local width = math.max(60, math.min(vim.o.columns - 4, math.floor(vim.o.columns * 0.85)))
  local height = math.max(16, math.min(vim.o.lines - 4, math.floor(vim.o.lines * 0.80)))
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Config Update (q: close) ",
    title_pos = "center",
  })

  local function close_win()
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end

  vim.keymap.set("n", "q", close_win, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<Esc>", close_win, { buffer = buf, nowait = true })

  local script = table.concat({
    "set -euo pipefail",
    "TMP_DIR=$(mktemp -d)",
    "trap 'rm -rf \"$TMP_DIR\"' EXIT",
    "echo 'Cloning repository: " .. repo_url .. "'",
    "git clone --depth=1 " .. vim.fn.shellescape(repo_url) .. " \"$TMP_DIR/nvim\"",
    "TARGET=" .. vim.fn.shellescape(target),
    "if [ -L \"$TARGET\" ]; then rm -f \"$TARGET\"; else rm -rf \"$TARGET\"; fi",
    "mv \"$TMP_DIR/nvim\" \"$TARGET\"",
    "chmod +x \"$TARGET/install.sh\"",
    "\"$TARGET/install.sh\" --reinstall",
    "echo ''",
    "echo 'Update complete. Restart Neovim to apply all changes.'",
  }, "\n")

  vim.fn.jobstart({ "bash", "-c", script }, {
    term = true,
    on_exit = function()
      vim.schedule(function()
        vim.cmd("stopinsert")
      end)
    end,
  })
  vim.cmd("startinsert")
end

function M.setup()
  vim.api.nvim_create_user_command("Update", function()
    M.run()
  end, {})

  vim.cmd("cnoreabbrev <expr> update (getcmdtype() == ':' && getcmdline() ==# 'update') ? 'Update' : 'update'")
end

return M
