vim.keymap.set("n", "<Esc>", "<cmd>nohlsearch<cr>", { desc = "Clear search highlight" })
vim.keymap.set("n", "<C-h>", "<C-w>h", { desc = "Go to left window" })
vim.keymap.set("n", "<C-j>", "<C-w>j", { desc = "Go to lower window" })
vim.keymap.set("n", "<C-k>", "<C-w>k", { desc = "Go to upper window" })
vim.keymap.set("n", "<C-l>", "<C-w>l", { desc = "Go to right window" })
vim.keymap.set({ "n", "t" }, "<S-Left>", "<cmd>wincmd h<cr>", { desc = "Go to left window" })
vim.keymap.set({ "n", "t" }, "<S-Down>", "<cmd>wincmd j<cr>", { desc = "Go to lower window" })
vim.keymap.set({ "n", "t" }, "<S-Up>", "<cmd>wincmd k<cr>", { desc = "Go to upper window" })
vim.keymap.set({ "n", "t" }, "<S-Right>", "<cmd>wincmd l<cr>", { desc = "Go to right window" })
vim.keymap.set("n", "<leader>d", vim.diagnostic.open_float, { desc = "Line diagnostics" })
vim.keymap.set("n", "<leader>q", function()
  if vim.fn.getloclist(0, { winid = 0 }).winid ~= 0 then
    vim.cmd("lclose")
  else
    vim.diagnostic.setloclist({ open = false })
    vim.cmd("lopen")
  end
end, { desc = "Toggle diagnostic quickfix list" })
local function is_user_buffer(buf)
  return vim.api.nvim_buf_is_valid(buf)
    and vim.bo[buf].buflisted
    and (vim.bo[buf].buftype == "" or vim.bo[buf].filetype == "image_nvim")
end

local function delete_buffer(buf)
  if not buf or buf == 0 then
    local win = vim.api.nvim_get_current_win()
    local cur_buf = vim.api.nvim_get_current_buf()
    local ok, wintabs = pcall(require, "config.wintabs")
    if ok and wintabs.is_editor_win(win) then
      wintabs.close_buf(win, cur_buf)
      return
    end
    buf = cur_buf
  end
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local is_image = vim.bo[buf].filetype == "image_nvim"
  if vim.bo[buf].buftype ~= "" and not is_image then
    return
  end
  if not is_image and vim.bo[buf].modified then
    vim.notify("Buffer has unsaved changes", vim.log.levels.WARN)
    return
  end

  local alt = vim.fn.bufnr("#")
  local replacement = nil
  if alt > 0 and alt ~= buf and is_user_buffer(alt) then
    replacement = alt
  else
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if b ~= buf and is_user_buffer(b) then
        replacement = b
        break
      end
    end
  end

  if not replacement then
    replacement = vim.api.nvim_create_buf(true, false)
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_set_buf(win, replacement)
    end
  end

  if is_image then
    pcall(function()
      local image_api = require("image")
      for _, img in ipairs(image_api.get_images({ buffer = buf })) do
        img:clear()
      end
    end)
  end

  if vim.api.nvim_buf_is_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = is_image })
  end

  pcall(function()
    require("config.wintabs").refresh()
  end)
end

_G._nvim_delete_buffer = delete_buffer

vim.keymap.set("n", "<leader>bd", function()
  delete_buffer(0)
end, { desc = "Delete buffer" })

local function save_current_buffer()
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" or vim.bo[buf].filetype == "image_nvim" then
    return false
  end
  if vim.api.nvim_buf_get_name(buf) == "" then
    vim.notify("Buffer has no file name", vim.log.levels.WARN)
    return false
  end
  local ok, err = pcall(vim.cmd, "write")
  if not ok then
    vim.notify(tostring(err), vim.log.levels.ERROR)
    return false
  end
  return true
end

vim.keymap.set("n", "SS", function()
  save_current_buffer()
end, { desc = "Save current buffer" })

vim.keymap.set("n", "ZZ", function()
  local buf = vim.api.nvim_get_current_buf()
  local is_image = vim.bo[buf].filetype == "image_nvim"
  if vim.bo[buf].buftype ~= "" and not is_image then
    return
  end
  if not is_image and vim.bo[buf].modified then
    if not save_current_buffer() then
      return
    end
  end
  delete_buffer(0)
end, { desc = "Save and close current buffer" })

local function format_code(is_visual)
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].modifiable then
    if is_visual then
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
    end
    return
  end

  local clients = vim.lsp.get_clients({ bufnr = buf })
  local has_range = false
  local has_full = false
  for _, c in ipairs(clients) do
    if c:supports_method("textDocument/rangeFormatting", buf) then
      has_range = true
    end
    if c:supports_method("textDocument/formatting", buf) then
      has_full = true
    end
  end

  if is_visual then
    if has_range then
      vim.lsp.buf.format({ bufnr = buf, async = false, timeout_ms = 1000 })
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
      return
    end
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
    if has_full then
      vim.lsp.buf.format({ bufnr = buf, async = false, timeout_ms = 1000 })
      return
    end
    vim.cmd("normal! gv=")
    return
  end

  if has_full then
    vim.lsp.buf.format({ bufnr = buf, async = false, timeout_ms = 1000 })
    return
  end

  local view = vim.fn.winsaveview()
  vim.cmd("keepjumps normal! gg=G")
  vim.fn.winrestview(view)
end

vim.keymap.set("n", "gq", function()
  format_code(false)
end, { desc = "Format current buffer" })

vim.keymap.set("x", "gq", function()
  format_code(true)
end, { desc = "Format visual selection" })

local scroll_anchors = {}

local function get_mouse_scroll_step()
  local step = tonumber(vim.o.mousescroll:match("ver:(%d+)"))
  return step and step > 0 and step or 3
end

local function scroll_in_win(win, cmd_key, count)
  if not vim.api.nvim_win_is_valid(win) then
    return
  end
  vim.api.nvim_win_call(win, function()
    local buf = vim.api.nvim_get_current_buf()
    if vim.bo[buf].buftype ~= "" and vim.bo[buf].filetype ~= "markdown" then
      vim.cmd("normal! " .. count .. cmd_key)
      return
    end

    local cur_pos = vim.api.nvim_win_get_cursor(win)
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    local anchor = scroll_anchors[win]
    if
      not anchor
      or anchor.buf ~= buf
      or anchor.tick ~= tick
      or not anchor.last_pos
      or cur_pos[1] ~= anchor.last_pos[1]
      or cur_pos[2] ~= anchor.last_pos[2]
    then
      anchor = {
        buf = buf,
        lnum = cur_pos[1],
        col = cur_pos[2],
        tick = tick,
        had_cursorline = vim.wo[win].cursorline,
      }
      scroll_anchors[win] = anchor
    end

    vim.cmd("normal! " .. count .. cmd_key)
    vim.cmd("redraw")

    local top = vim.fn.line("w0", win)
    local bot = vim.fn.line("w$", win)
    local line_count = vim.api.nvim_buf_line_count(buf)
    local target_lnum = math.min(anchor.lnum, line_count)
    if target_lnum >= top and target_lnum <= bot then
      local line_text = vim.api.nvim_buf_get_lines(buf, target_lnum - 1, target_lnum, false)[1] or ""
      local target_col = math.min(anchor.col, math.max(0, #line_text - 1))
      pcall(vim.api.nvim_win_set_cursor, win, { target_lnum, target_col })
      vim.wo[win].cursorline = anchor.had_cursorline
    else
      vim.wo[win].cursorline = false
    end

    anchor.last_pos = vim.api.nvim_win_get_cursor(win)
  end)
end

local function clear_anchor(win)
  local anchor = scroll_anchors[win]
  if anchor and vim.api.nvim_win_is_valid(win) then
    vim.wo[win].cursorline = anchor.had_cursorline
  end
  scroll_anchors[win] = nil
end

local function mouse_scroll(cmd_key)
  local mwin = vim.fn.getmousepos().winid
  local win = (mwin > 0 and vim.api.nvim_win_is_valid(mwin)) and mwin or vim.api.nvim_get_current_win()
  scroll_in_win(win, cmd_key, get_mouse_scroll_step())
end

local ctrl_e = vim.api.nvim_replace_termcodes("<C-e>", true, false, true)
local ctrl_y = vim.api.nvim_replace_termcodes("<C-y>", true, false, true)

vim.keymap.set({ "n", "v" }, "<ScrollWheelDown>", function()
  mouse_scroll(ctrl_e)
end, { desc = "Scroll down keeping cursor anchor" })

vim.keymap.set({ "n", "v" }, "<ScrollWheelUp>", function()
  mouse_scroll(ctrl_y)
end, { desc = "Scroll up keeping cursor anchor" })

vim.keymap.set({ "n", "v" }, "<C-e>", function()
  scroll_in_win(vim.api.nvim_get_current_win(), ctrl_e, vim.v.count1)
end, { desc = "Scroll down keeping cursor anchor" })

vim.keymap.set({ "n", "v" }, "<C-y>", function()
  scroll_in_win(vim.api.nvim_get_current_win(), ctrl_y, vim.v.count1)
end, { desc = "Scroll up keeping cursor anchor" })

local scroll_group = vim.api.nvim_create_augroup("scroll_anchor_cleanup", { clear = true })

vim.api.nvim_create_autocmd("CursorMoved", {
  group = scroll_group,
  callback = function()
    local win = vim.api.nvim_get_current_win()
    local anchor = scroll_anchors[win]
    if not anchor then
      return
    end
    local pos = vim.api.nvim_win_get_cursor(win)
    if not anchor.last_pos or pos[1] ~= anchor.last_pos[1] or pos[2] ~= anchor.last_pos[2] then
      clear_anchor(win)
    end
  end,
})

vim.api.nvim_create_autocmd("InsertEnter", {
  group = scroll_group,
  callback = function()
    clear_anchor(vim.api.nvim_get_current_win())
  end,
})
