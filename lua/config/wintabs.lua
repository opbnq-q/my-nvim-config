local M = {}

local state = {
  wins = {},
  pending = {},
  clicks = {},
  win_clicks = {},
  next_click = 1,
  last_editor_win = nil,
  prev_editor_win = nil,
}

local function icon_str(code)
  return vim.fn.nr2char(code)
end

local function note_editor_focus(win)
  if state.last_editor_win and state.last_editor_win ~= win and vim.api.nvim_win_is_valid(state.last_editor_win) then
    state.prev_editor_win = state.last_editor_win
  end
  state.last_editor_win = win
end

local function find_other_editor_win(skip_win)
  local tab = vim.api.nvim_win_is_valid(skip_win) and vim.api.nvim_win_get_tabpage(skip_win)
    or vim.api.nvim_get_current_tabpage()
  local candidates = { state.prev_editor_win, state.last_editor_win }
  for _, win in ipairs(candidates) do
    if win and win ~= skip_win and M.is_editor_win(win) and vim.api.nvim_win_get_tabpage(win) == tab then
      return win
    end
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if win ~= skip_win and M.is_editor_win(win) then
      return win
    end
  end
  return nil
end

local function is_tab_buf(buf)
  if not buf or not vim.api.nvim_buf_is_valid(buf) or not vim.bo[buf].buflisted then
    return false
  end
  local bt = vim.bo[buf].buftype
  local ft = vim.bo[buf].filetype
  if bt ~= "" and ft ~= "image_nvim" then
    return false
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" and not vim.bo[buf].modified then
    return false
  end
  if name ~= "" and vim.fn.isdirectory(name) == 1 then
    return false
  end
  return true
end

function M.is_editor_win(win)
  if not win or not vim.api.nvim_win_is_valid(win) then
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
  if ft == "neo-tree" or ft == "helpdesk" then
    return false
  end
  return bt == "" or ft == "image_nvim"
end

function M.focus_editor_win()
  local cur = vim.api.nvim_get_current_win()
  if M.is_editor_win(cur) then
    state.last_editor_win = cur
    return cur
  end
  local cur_tab = vim.api.nvim_get_current_tabpage()
  if M.is_editor_win(state.last_editor_win) and vim.api.nvim_win_get_tabpage(state.last_editor_win) == cur_tab then
    vim.api.nvim_set_current_win(state.last_editor_win)
    return state.last_editor_win
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if M.is_editor_win(win) then
      vim.api.nvim_set_current_win(win)
      state.last_editor_win = win
      return win
    end
  end
  vim.cmd("topleft split")
  local win = vim.api.nvim_get_current_win()
  vim.wo[win].winfixbuf = false
  state.last_editor_win = win
  return win
end

local function setup_highlights()
  vim.api.nvim_set_hl(0, "WinTabFill", { bg = "NONE" })
  vim.api.nvim_set_hl(0, "WinTabIndicator", { fg = "#7aa2f7", bg = "NONE", bold = true })
  vim.api.nvim_set_hl(0, "WinTabIndicatorDim", { fg = "#565f89", bg = "NONE" })
  vim.api.nvim_set_hl(0, "WinTabActive", { fg = "#c0caf5", bg = "NONE", bold = true, italic = true })
  vim.api.nvim_set_hl(0, "WinTabActiveDim", { fg = "#a9b1d6", bg = "NONE", bold = true })
  vim.api.nvim_set_hl(0, "WinTabInactive", { fg = "#565f89", bg = "NONE", italic = true })
  vim.api.nvim_set_hl(0, "WinTabSep", { fg = "#3b4261", bg = "NONE" })
  vim.api.nvim_set_hl(0, "WinTabModified", { fg = "#e0af68", bg = "NONE", bold = true })
end

local function escape_stl(text)
  return (text:gsub("%%", "%%%%"))
end

local function clear_win_clicks(win)
  local ids = state.win_clicks[win]
  if ids then
    for _, id in ipairs(ids) do
      state.clicks[id] = nil
    end
  end
  state.win_clicks[win] = nil
end

local function alloc_click(win, action, buf)
  local id = state.next_click
  state.next_click = id + 1
  state.clicks[id] = { win = win, action = action, buf = buf }
  state.win_clicks[win] = state.win_clicks[win] or {}
  table.insert(state.win_clicks[win], id)
  return id
end

local function prune_win(win)
  local entry = state.wins[win]
  if not entry then
    return nil
  end
  local alive = {}
  local seen = {}
  for _, buf in ipairs(entry.bufs) do
    if not seen[buf] and is_tab_buf(buf) then
      seen[buf] = true
      table.insert(alive, buf)
    end
  end
  entry.bufs = alive
  if entry.active and not seen[entry.active] then
    entry.active = nil
  end
  return entry
end

local function split_parts(path)
  local parts = {}
  for part in path:gmatch("[^/\\]+") do
    table.insert(parts, part)
  end
  return parts
end

local function compute_labels(bufs)
  local bases = {}
  local base_counts = {}
  local paths = {}
  for _, buf in ipairs(bufs) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name == "" then
      bases[buf] = "[No Name]"
      paths[buf] = {}
    else
      local base = vim.fn.fnamemodify(name, ":t")
      bases[buf] = base
      base_counts[base] = (base_counts[base] or 0) + 1
      paths[buf] = split_parts(name)
    end
  end

  local labels = {}
  for _, buf in ipairs(bufs) do
    local base = bases[buf]
    if base == "[No Name]" or (base_counts[base] or 0) <= 1 then
      labels[buf] = base
    else
      local parts = paths[buf]
      local depth = 2
      local chosen = base
      while depth <= #parts do
        local start_idx = #parts - depth + 1
        local candidate = table.concat(parts, "/", start_idx, #parts)
        local clash = false
        for _, other in ipairs(bufs) do
          if other ~= buf and bases[other] == base then
            local oparts = paths[other]
            local ostart = math.max(1, #oparts - depth + 1)
            local ocand = table.concat(oparts, "/", ostart, #oparts)
            if ocand == candidate then
              clash = true
              break
            end
          end
        end
        chosen = candidate
        if not clash then
          break
        end
        depth = depth + 1
      end
      labels[buf] = chosen
    end
  end
  return labels
end

local function get_icon(buf, active)
  local ok, devicons = pcall(require, "nvim-web-devicons")
  if not ok then
    return "", ""
  end
  local name = vim.api.nvim_buf_get_name(buf)
  local base = name ~= "" and vim.fn.fnamemodify(name, ":t") or ""
  local ext = name ~= "" and vim.fn.fnamemodify(name, ":e") or ""
  if ext == "" then
    ext = nil
  end
  local icon, hl = devicons.get_icon(base, ext, { default = false })
  if not icon and base:sub(1, 1) == "." and #base > 1 then
    icon, hl = devicons.get_icon(base, base:sub(2), { default = false })
  end
  if not icon and buf and vim.api.nvim_buf_is_valid(buf) then
    local ft = vim.bo[buf].filetype
    if ft and ft ~= "" then
      icon, hl = devicons.get_icon_by_filetype(ft, { default = false })
    end
  end
  if not icon then
    icon, hl = devicons.get_icon(base, ext, { default = true })
  end
  if not icon then
    return "", ""
  end
  if active and hl and hl ~= "" then
    return escape_stl(icon) .. " ", "%#" .. hl .. "#"
  end
  return escape_stl(icon) .. " ", "%#WinTabInactive#"
end

local function render_win(win)
  if not M.is_editor_win(win) then
    return
  end
  if state.pending[win] ~= nil then
    return
  end
  local cur_buf = vim.api.nvim_win_get_buf(win)
  if not state.wins[win] then
    state.wins[win] = {
      bufs = {},
      active = nil,
    }
  end
  local entry = prune_win(win)
  if entry and is_tab_buf(cur_buf) then
    local found = false
    for _, b in ipairs(entry.bufs) do
      if b == cur_buf then
        found = true
        break
      end
    end
    if not found then
      table.insert(entry.bufs, cur_buf)
    end
    entry.active = cur_buf
  end
  if not entry or #entry.bufs == 0 then
    clear_win_clicks(win)
    if entry then
      entry.last_sig = ""
    end
    if vim.wo[win].winbar ~= "" then
      vim.wo[win].winbar = ""
    end
    return
  end

  local focused = win == vim.api.nvim_get_current_win()
  local sig_parts = { focused and "1" or "0", tostring(cur_buf) }
  for _, buf in ipairs(entry.bufs) do
    table.insert(sig_parts, tostring(buf) .. ":" .. (vim.bo[buf].modified and "1" or "0") .. ":" .. vim.api.nvim_buf_get_name(buf))
  end
  local sig = table.concat(sig_parts, "|")
  if entry.last_sig == sig and vim.wo[win].winbar ~= "" then
    return
  end
  entry.last_sig = sig

  clear_win_clicks(win)
  local labels = compute_labels(entry.bufs)
  local bar_ind = icon_str(0x258e)
  local sep_char = icon_str(0x2502)
  local close_char = icon_str(0x00d7)
  local mod_char = icon_str(0x25cf)

  local parts = {}
  for idx, buf in ipairs(entry.bufs) do
    local is_active = buf == cur_buf
    local select_id = alloc_click(win, "select", buf)
    local close_id = alloc_click(win, "close", buf)
    local text_hl = is_active and (focused and "%#WinTabActive#" or "%#WinTabActiveDim#") or "%#WinTabInactive#"
    local ind_hl = is_active and (focused and "%#WinTabIndicator#" or "%#WinTabIndicatorDim#") or "%#WinTabFill#"
    local ind_glyph = is_active and bar_ind or " "
    local icon, icon_hl = get_icon(buf, is_active)
    local label = escape_stl(labels[buf] or "[No Name]")
    local mod = vim.bo[buf].modified and ("%#WinTabModified# " .. mod_char) or ""
    local sep = idx < #entry.bufs and ("%#WinTabSep#" .. sep_char) or ""

    local tab = string.format(
      "%s%s%%%d@v:lua._nvim_wintab_click@ %s%s%s%s%s %%X%s%%%d@v:lua._nvim_wintab_click@%s %%X%s",
      ind_hl,
      ind_glyph,
      select_id,
      icon_hl,
      icon,
      text_hl,
      label,
      mod,
      text_hl,
      close_id,
      close_char,
      sep
    )
    table.insert(parts, tab)
  end

  vim.wo[win].winbar = table.concat(parts, "") .. "%#WinTabFill#%="
end

function M.refresh()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if M.is_editor_win(win) then
      render_win(win)
    end
  end
end

local function ensure_win(win)
  if not M.is_editor_win(win) then
    state.pending[win] = nil
    return nil
  end
  if state.pending[win] ~= nil then
    state.pending[win] = nil
    local cur = vim.api.nvim_win_get_buf(win)
    state.wins[win] = {
      bufs = is_tab_buf(cur) and { cur } or {},
      active = is_tab_buf(cur) and cur or nil,
    }
    if win == vim.api.nvim_get_current_win() then
      note_editor_focus(win)
    end
    render_win(win)
    return state.wins[win]
  end
  if not state.wins[win] then
    local cur = vim.api.nvim_win_get_buf(win)
    state.wins[win] = {
      bufs = is_tab_buf(cur) and { cur } or {},
      active = is_tab_buf(cur) and cur or nil,
    }
  end
  return prune_win(win)
end

local function record_buf(win, buf)
  if not M.is_editor_win(win) then
    return
  end
  if state.pending[win] ~= nil then
    if buf == state.pending[win] then
      return
    end
    state.pending[win] = nil
    state.wins[win] = {
      bufs = is_tab_buf(buf) and { buf } or {},
      active = is_tab_buf(buf) and buf or nil,
    }
    if win == vim.api.nvim_get_current_win() then
      note_editor_focus(win)
    end
    render_win(win)
    return
  end
  local entry = ensure_win(win)
  if not entry then
    return
  end
  if is_tab_buf(buf) then
    local found = false
    for _, b in ipairs(entry.bufs) do
      if b == buf then
        found = true
        break
      end
    end
    if not found then
      table.insert(entry.bufs, buf)
    end
    entry.active = buf
  end
  if win == vim.api.nvim_get_current_win() then
    note_editor_focus(win)
  end
  render_win(win)
end

local function other_editor_wins_use_buf(skip_win, buf)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if win ~= skip_win and M.is_editor_win(win) then
      if vim.api.nvim_win_get_buf(win) == buf then
        return true
      end
      local entry = prune_win(win)
      if entry then
        for _, b in ipairs(entry.bufs) do
          if b == buf then
            return true
          end
        end
      end
    end
  end
  return false
end

local function find_neotree_win(tab)
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(w) then
      local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].filetype == "neo-tree" then
        return w
      end
    end
  end
  return nil
end

local function close_empty_editor_win(win)
  if not vim.api.nvim_win_is_valid(win) then
    return true
  end
  local other_win = find_other_editor_win(win)
  if other_win then
    if vim.api.nvim_get_current_win() == win then
      vim.api.nvim_set_current_win(other_win)
      note_editor_focus(other_win)
    end
    state.wins[win] = nil
    state.pending[win] = nil
    clear_win_clicks(win)
    pcall(vim.api.nvim_win_close, win, true)
    return true
  end
  local tab = vim.api.nvim_win_get_tabpage(win)
  local tree_win = find_neotree_win(tab)
  if not tree_win then
    pcall(vim.cmd, "Neotree show")
    tree_win = find_neotree_win(tab)
  end
  if tree_win and vim.api.nvim_win_is_valid(tree_win) then
    vim.api.nvim_set_current_win(tree_win)
    state.wins[win] = nil
    state.pending[win] = nil
    clear_win_clicks(win)
    if state.last_editor_win == win then
      state.last_editor_win = nil
    end
    if state.prev_editor_win == win then
      state.prev_editor_win = nil
    end
    pcall(vim.api.nvim_win_close, win, true)
    return true
  end
  return false
end

function M.close_buf(win, buf)
  if not M.is_editor_win(win) then
    return
  end
  if not buf or buf == 0 then
    buf = vim.api.nvim_win_get_buf(win)
  end
  if not vim.api.nvim_buf_is_valid(buf) then
    prune_win(win)
    render_win(win)
    return
  end

  local is_image = vim.bo[buf].filetype == "image_nvim"
  if vim.bo[buf].buftype ~= "" and not is_image then
    return
  end

  local used_elsewhere = other_editor_wins_use_buf(win, buf)
  if not used_elsewhere and not is_image and vim.bo[buf].modified then
    vim.notify("Buffer has unsaved changes", vim.log.levels.WARN)
    return
  end

  local entry = ensure_win(win)
  local next_buf = nil
  if entry then
    local idx = nil
    for i, b in ipairs(entry.bufs) do
      if b == buf then
        idx = i
        break
      end
    end
    if idx then
      table.remove(entry.bufs, idx)
      if #entry.bufs > 0 then
        local target_idx = math.min(idx, #entry.bufs)
        next_buf = entry.bufs[target_idx]
      end
    elseif #entry.bufs > 0 then
      next_buf = entry.bufs[#entry.bufs]
    end
  end

  local cur_in_win = vim.api.nvim_win_get_buf(win)
  if cur_in_win == buf then
    if next_buf then
      vim.api.nvim_win_set_buf(win, next_buf)
      if entry then
        entry.active = is_tab_buf(next_buf) and next_buf or nil
      end
    else
      if not close_empty_editor_win(win) then
        local replacement = vim.api.nvim_create_buf(true, false)
        vim.api.nvim_win_set_buf(win, replacement)
        if entry then
          entry.active = nil
        end
      end
    end
  elseif entry and #entry.bufs == 0 then
    local other_win = find_other_editor_win(win)
    if other_win and not is_tab_buf(cur_in_win) then
      state.wins[win] = nil
      state.pending[win] = nil
      clear_win_clicks(win)
      pcall(vim.api.nvim_win_close, win, true)
    end
  end

  if not used_elsewhere then
    state.in_close_buf = true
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
    state.in_close_buf = false
  end

  M.refresh()
end

function M.cycle(step)
  local win = M.focus_editor_win()
  local entry = ensure_win(win)
  if not entry or #entry.bufs == 0 then
    return
  end
  local cur = vim.api.nvim_win_get_buf(win)
  local idx = 1
  for i, b in ipairs(entry.bufs) do
    if b == cur then
      idx = i
      break
    end
  end
  local target_idx = ((idx - 1 + step) % #entry.bufs) + 1
  local target = entry.bufs[target_idx]
  if target and vim.api.nvim_buf_is_valid(target) then
    vim.api.nvim_win_set_buf(win, target)
    entry.active = target
    render_win(win)
  end
end

_G._nvim_wintab_click = function(id, _, button, _)
  local info = state.clicks[id]
  if not info then
    return
  end
  local win = info.win
  local buf = info.buf
  if not M.is_editor_win(win) then
    return
  end
  if info.action == "close" or button == "m" or button == "r" then
    vim.schedule(function()
      M.close_buf(win, buf)
    end)
    return
  end
  if vim.api.nvim_buf_is_valid(buf) then
    vim.schedule(function()
      if not M.is_editor_win(win) or not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      vim.api.nvim_set_current_win(win)
      vim.api.nvim_set_current_buf(buf)
      state.last_editor_win = win
      local entry = ensure_win(win)
      if entry then
        entry.active = buf
      end
      M.refresh()
    end)
  end
end

local function seed_initial_window()
  local first_win = nil
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if M.is_editor_win(win) then
      first_win = win
      break
    end
  end
  if not first_win then
    return
  end
  local cur = vim.api.nvim_win_get_buf(first_win)
  local bufs = {}
  local seen = {}
  if state.wins[first_win] then
    for _, buf in ipairs(state.wins[first_win].bufs) do
      if is_tab_buf(buf) and not seen[buf] then
        seen[buf] = true
        table.insert(bufs, buf)
      end
    end
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if is_tab_buf(buf) and not seen[buf] then
      seen[buf] = true
      table.insert(bufs, buf)
    end
  end
  state.wins[first_win] = {
    bufs = bufs,
    active = is_tab_buf(cur) and cur or bufs[1],
  }
  state.last_editor_win = first_win
  M.refresh()
end

local function has_any_tab_buf()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if is_tab_buf(buf) then
      return true
    end
  end
  return false
end

local function collapse_empty_startup_to_neotree()
  if state.startup_handled then
    return
  end
  if has_any_tab_buf() then
    state.startup_handled = true
    return
  end
  local tree_win = nil
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_is_valid(w) and vim.bo[vim.api.nvim_win_get_buf(w)].filetype == "neo-tree" then
      tree_win = w
      break
    end
  end
  if not tree_win then
    return
  end
  state.startup_handled = true
  local to_close = {}
  local to_delete = {}
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if M.is_editor_win(w) then
      local b = vim.api.nvim_win_get_buf(w)
      if not is_tab_buf(b) and not vim.bo[b].modified then
        table.insert(to_close, w)
        table.insert(to_delete, b)
      else
        return
      end
    end
  end
  if #to_close == 0 then
    return
  end
  vim.api.nvim_set_current_win(tree_win)
  for _, w in ipairs(to_close) do
    state.wins[w] = nil
    state.pending[w] = nil
    clear_win_clicks(w)
    if state.last_editor_win == w then
      state.last_editor_win = nil
    end
    if state.prev_editor_win == w then
      state.prev_editor_win = nil
    end
    pcall(vim.api.nvim_win_close, w, true)
  end
  for _, b in ipairs(to_delete) do
    if vim.api.nvim_buf_is_valid(b) and #vim.fn.win_findbuf(b) == 0 then
      pcall(vim.api.nvim_buf_delete, b, { force = true })
    end
  end
end

function M.setup()
  vim.o.showtabline = 0
  setup_highlights()
  seed_initial_window()

  local group = vim.api.nvim_create_augroup("wintabs", { clear = true })

  vim.api.nvim_create_autocmd("VimEnter", {
    group = group,
    callback = function()
      seed_initial_window()
      vim.schedule(function()
        if not state.startup_handled and not has_any_tab_buf() then
          if #vim.api.nvim_list_uis() > 0 and vim.fn.argc() == 0 then
            pcall(vim.cmd, "Neotree show")
          end
          collapse_empty_startup_to_neotree()
        end
      end)
    end,
  })

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "neo-tree",
    callback = function()
      if not state.startup_handled then
        vim.schedule(collapse_empty_startup_to_neotree)
      end
    end,
  })

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      setup_highlights()
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd("WinNew", {
    group = group,
    callback = function()
      local win = vim.api.nvim_get_current_win()
      state.pending[win] = vim.api.nvim_win_get_buf(win)
      vim.schedule(function()
        if state.pending[win] ~= nil then
          ensure_win(win)
        end
      end)
    end,
  })

  vim.api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      local win = vim.api.nvim_get_current_win()
      if state.pending[win] == nil and M.is_editor_win(win) then
        note_editor_focus(win)
      end
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
    group = group,
    callback = function(args)
      local win = vim.api.nvim_get_current_win()
      if M.is_editor_win(win) then
        local buf = args.buf or vim.api.nvim_win_get_buf(win)
        if vim.api.nvim_win_get_buf(win) == buf then
          record_buf(win, buf)
        end
        if vim.api.nvim_buf_is_valid(buf) and not vim.bo[buf].buflisted then
          vim.schedule(function()
            M.refresh()
          end)
        end
      end
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = "buflisted",
    callback = function()
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd({ "BufModifiedSet", "BufWritePost", "BufFilePost" }, {
    group = group,
    callback = function()
      M.refresh()
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      local win = tonumber(args.match)
      if not win then
        return
      end
      state.wins[win] = nil
      state.pending[win] = nil
      clear_win_clicks(win)
      if state.last_editor_win == win then
        state.last_editor_win = nil
      end
      if state.prev_editor_win == win then
        state.prev_editor_win = nil
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
    group = group,
    callback = function(args)
      if state.in_close_buf then
        return
      end
      local dead = args.buf
      local was_tracked = false
      for _, entry in pairs(state.wins) do
        for _, b in ipairs(entry.bufs) do
          if b == dead then
            was_tracked = true
            break
          end
        end
        if was_tracked then
          break
        end
      end
      if not was_tracked then
        return
      end
      vim.schedule(function()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          if M.is_editor_win(win) and state.wins[win] then
            local entry = state.wins[win]
            local alive = {}
            for _, b in ipairs(entry.bufs) do
              if b ~= dead and is_tab_buf(b) then
                table.insert(alive, b)
              end
            end
            entry.bufs = alive
            local cur = vim.api.nvim_win_get_buf(win)
            if cur == dead or not is_tab_buf(cur) then
              if #entry.bufs > 0 then
                local target = entry.bufs[#entry.bufs]
                vim.api.nvim_win_set_buf(win, target)
                entry.active = target
                if cur ~= dead and vim.api.nvim_buf_is_valid(cur) and vim.api.nvim_buf_get_name(cur) == "" and not vim.bo[cur].modified and #vim.fn.win_findbuf(cur) == 0 then
                  pcall(vim.api.nvim_buf_delete, cur, { force = true })
                end
              elseif not vim.bo[cur].modified then
                if close_empty_editor_win(win) and cur ~= dead and vim.api.nvim_buf_is_valid(cur) and vim.api.nvim_buf_get_name(cur) == "" and #vim.fn.win_findbuf(cur) == 0 then
                  pcall(vim.api.nvim_buf_delete, cur, { force = true })
                end
              end
            end
          end
        end
        M.refresh()
      end)
    end,
  })

  vim.keymap.set("n", "<S-h>", function()
    M.cycle(-1)
  end, { desc = "Prev buffer in split" })
  vim.keymap.set("n", "<S-l>", function()
    M.cycle(1)
  end, { desc = "Next buffer in split" })
  vim.keymap.set("n", "<Tab>", function()
    M.cycle(1)
  end, { desc = "Next buffer in split" })
  vim.keymap.set("n", "<S-Tab>", function()
    M.cycle(-1)
  end, { desc = "Prev buffer in split" })
end

return M
