local M = {}

local state = {
  terms = {},
  active = nil,
  win = nil,
  next_id = 1,
}

local function valid_win(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function valid_buf(buf)
  return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

local function prune()
  local alive = {}
  for _, t in ipairs(state.terms) do
    if valid_buf(t.buf) then
      table.insert(alive, t)
    end
  end
  state.terms = alive
  if #state.terms == 0 then
    state.active = nil
  elseif not state.active or state.active > #state.terms then
    state.active = #state.terms
  elseif state.active < 1 then
    state.active = 1
  end
end

local function refresh_bars()
  if not valid_win(state.win) then
    return
  end
  local tabs = {}
  for idx, t in ipairs(state.terms) do
    local hl = idx == state.active and "%#TabLineSel#" or "%#TabLine#"
    local marker = idx == state.active and "*" or " "
    table.insert(tabs, string.format("%s%%%d@v:lua._nvim_term_tab@ %s %s %%X", hl, idx, marker, t.name))
  end
  vim.wo[state.win].winbar = table.concat(tabs, " ") .. "%#TabLineFill#%="

  local buttons = table.concat({
    "%#DiagnosticInfo#%1@v:lua._nvim_term_btn@ [ + New: <Space>tn ] %X",
    "%#DiagnosticError#%2@v:lua._nvim_term_btn@ [ x Kill: <Space>tx ] %X",
    "%#TabLine#%3@v:lua._nvim_term_btn@ [ < Prev: <Space>th ] %X",
    "%#TabLine#%4@v:lua._nvim_term_btn@ [ > Next: <Space>tl ] %X",
    "%#StatusLine#%=",
    "%#DiagnosticHint#%5@v:lua._nvim_term_btn@ [ _ Hide: <C-`> ] %X",
  }, " ")
  vim.wo[state.win].statusline = buttons
  vim.cmd("redrawstatus")
end

local function configure_win(win)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].cursorline = false
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].foldenable = false
  vim.wo[win].winfixheight = true
  vim.wo[win].winfixbuf = true
end

local function open_split()
  local height = math.max(10, math.floor(vim.o.lines * 0.30))
  vim.cmd("botright " .. height .. "split")
  state.win = vim.api.nvim_get_current_win()
  configure_win(state.win)
end

local function focus_active(enter_insert)
  prune()
  if #state.terms == 0 then
    if valid_win(state.win) then
      pcall(vim.api.nvim_win_close, state.win, true)
    end
    state.win = nil
    return
  end
  local current = state.terms[state.active]
  if not valid_win(state.win) then
    open_split()
  end
  vim.wo[state.win].winfixbuf = false
  vim.api.nvim_win_set_buf(state.win, current.buf)
  configure_win(state.win)
  refresh_bars()
  if enter_insert then
    vim.api.nvim_set_current_win(state.win)
    vim.cmd("startinsert")
  end
end

local function remove_term_by_buf(buf)
  local removed_idx = nil
  for idx, t in ipairs(state.terms) do
    if t.buf == buf then
      removed_idx = idx
      break
    end
  end
  if not removed_idx then
    return
  end
  table.remove(state.terms, removed_idx)
  if #state.terms == 0 then
    state.active = nil
    if valid_win(state.win) then
      pcall(vim.api.nvim_win_close, state.win, true)
    end
    state.win = nil
  else
    if state.active and state.active > #state.terms then
      state.active = #state.terms
    end
    if valid_win(state.win) then
      focus_active(false)
    end
  end
  if valid_buf(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
end

function M.hide()
  if valid_win(state.win) then
    vim.cmd("stopinsert")
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  state.win = nil
end

function M.show()
  prune()
  if #state.terms == 0 then
    M.new_term()
    return
  end
  focus_active(true)
end

function M.toggle()
  if valid_win(state.win) then
    M.hide()
  else
    M.show()
  end
end

function M.new_term()
  prune()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].buflisted = false
  vim.bo[buf].swapfile = false

  if not valid_win(state.win) then
    open_split()
  else
    vim.api.nvim_set_current_win(state.win)
  end

  vim.wo[state.win].winfixbuf = false
  vim.api.nvim_win_set_buf(state.win, buf)
  configure_win(state.win)

  local id = state.next_id
  state.next_id = id + 1
  local shell_name = vim.fn.fnamemodify(vim.o.shell, ":t")
  if shell_name == "" then
    shell_name = "term"
  end

  local job = vim.fn.jobstart(vim.o.shell, {
    term = true,
    on_exit = function()
      vim.schedule(function()
        remove_term_by_buf(buf)
      end)
    end,
  })

  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].buflisted = false

  table.insert(state.terms, {
    id = id,
    buf = buf,
    job = job,
    name = id .. ":" .. shell_name,
  })
  state.active = #state.terms

  vim.keymap.set("t", "<Esc><Esc>", [[<C-\><C-n>]], { buffer = buf, nowait = true })
  vim.keymap.set("n", "q", M.hide, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<Tab>", M.next_term, { buffer = buf, nowait = true })
  vim.keymap.set("n", "<S-Tab>", M.prev_term, { buffer = buf, nowait = true })

  refresh_bars()
  vim.cmd("startinsert")
end

function M.kill_current()
  prune()
  if #state.terms == 0 or not state.active then
    return
  end
  local target = state.terms[state.active]
  if not target then
    return
  end
  if target.job and target.job > 0 then
    pcall(vim.fn.jobstop, target.job)
  end
  remove_term_by_buf(target.buf)
end

function M.select_term(idx)
  prune()
  if idx < 1 or idx > #state.terms then
    return
  end
  state.active = idx
  focus_active(false)
end

function M.next_term()
  prune()
  if #state.terms <= 1 then
    return
  end
  state.active = (state.active % #state.terms) + 1
  focus_active(false)
end

function M.prev_term()
  prune()
  if #state.terms <= 1 then
    return
  end
  state.active = ((state.active - 2) % #state.terms) + 1
  focus_active(false)
end

function M.get_state()
  return state
end

function M.setup()
  _G._nvim_term_tab = function(id)
    M.select_term(id)
  end

  _G._nvim_term_btn = function(id)
    if id == 1 then
      M.new_term()
    elseif id == 2 then
      M.kill_current()
    elseif id == 3 then
      M.prev_term()
    elseif id == 4 then
      M.next_term()
    elseif id == 5 then
      M.hide()
    end
  end

  vim.keymap.set({ "n", "t", "i" }, "<C-`>", M.toggle, { desc = "Toggle terminal" })
  vim.keymap.set("n", "<leader>tn", M.new_term, { desc = "New terminal" })
  vim.keymap.set("n", "<leader>tx", M.kill_current, { desc = "Kill terminal" })
  vim.keymap.set("n", "<leader>th", M.prev_term, { desc = "Prev terminal" })
  vim.keymap.set("n", "<leader>tl", M.next_term, { desc = "Next terminal" })
end

return M
