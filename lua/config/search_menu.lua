local M = {}

local ns_editor = vim.api.nvim_create_namespace("search_menu_editor")
local ns_results = vim.api.nvim_create_namespace("search_menu_results")
local ns_preview = vim.api.nvim_create_namespace("search_menu_preview")
local ns_header = vim.api.nvim_create_namespace("search_menu_header")

local state = {
  open = false,
  mode = "file",
  case_sensitive = false,
  whole_word = false,
  regex = false,
  goto_filter = "all",
  source_win = nil,
  source_buf = nil,
  source_pos = { 1, 0 },
  old_name = "",
  last_query = "",
  last_replace = "",
  wins = {},
  bufs = {},
  results = {},
  file_groups = {},
  result_to_row = {},
  row_to_result = {},
  row_to_file_first = {},
  selected = 1,
  header_zones = {},
  search_seq = 0,
  timer = nil,
  augroup = nil,
}

local bind_input_keys

local function setup_highlights()
  vim.api.nvim_set_hl(0, "SearchMenuTabActive", { fg = "#15161e", bg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuTab", { fg = "#a9b1d6", bg = "#24283b" })
  vim.api.nvim_set_hl(0, "SearchMenuToggleOn", { fg = "#15161e", bg = "#e0af68", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuToggleOff", { fg = "#7aa2f7", bg = "#24283b" })
  vim.api.nvim_set_hl(0, "SearchMenuAction", { fg = "#9ece6a", bg = "#24283b", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuClose", { fg = "#f7768e", bg = "#24283b", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuMatch", { fg = "#15161e", bg = "#e0af68", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuCurrent", { bg = "#2e3c64", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuFileHeader", { fg = "#7aa2f7", bg = "#1f2335", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuMeta", { fg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "SearchMenuDim", { fg = "#565f89" })
  vim.api.nvim_set_hl(0, "SearchMenuEditorMatch", { bg = "#3d59a1" })
  vim.api.nvim_set_hl(0, "SearchMenuEditorCurrent", { fg = "#15161e", bg = "#ff9e64", bold = true })
end

local function valid_win(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function valid_buf(buf)
  return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

local function make_scratch(filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  vim.b[buf].completion = false
  if filetype then
    vim.bo[buf].filetype = filetype
  end
  return buf
end

local function get_project_root()
  local path = valid_buf(state.source_buf) and vim.api.nvim_buf_get_name(state.source_buf) or ""
  local start = path ~= "" and vim.fs.dirname(path) or vim.fn.getcwd()
  local git_dir = vim.fs.find(".git", { path = start, upward = true })[1]
  if git_dir then
    return vim.fs.dirname(git_dir)
  end
  return vim.fn.getcwd()
end

local function find_rg()
  if vim.fn.executable("rg") == 1 then
    return "rg"
  end
  if vim.fn.executable("/opt/homebrew/bin/rg") == 1 then
    return "/opt/homebrew/bin/rg"
  end
  if vim.fn.executable("/usr/local/bin/rg") == 1 then
    return "/usr/local/bin/rg"
  end
  return nil
end

local function compile_regex(query)
  if not query or query == "" then
    return nil
  end
  local case_flag = state.case_sensitive and [[\C]] or [[\c]]
  local body
  if state.regex then
    body = [[\v]] .. query:gsub("\n", "")
  else
    local escaped = query:gsub("\\", "\\\\"):gsub("\n", "")
    body = [[\V]] .. escaped
  end
  local pattern
  if state.whole_word then
    pattern = case_flag .. [[\<]] .. body .. [[\m\>]]
  else
    pattern = case_flag .. body
  end
  local ok, rx = pcall(vim.regex, pattern)
  if not ok then
    return nil
  end
  return rx
end

local function find_line_matches(rx, line)
  local spans = {}
  if not rx or not line or line == "" then
    return spans
  end
  local pos = 0
  local len = #line
  while pos <= len do
    local sub = line:sub(pos + 1)
    local s, e = rx:match_str(sub)
    if not s then
      break
    end
    local abs_s = pos + s
    local abs_e = pos + e
    if abs_e > abs_s then
      table.insert(spans, { abs_s, abs_e })
      pos = abs_e
    else
      pos = abs_s + 1
    end
  end
  return spans
end

local function replace_in_line(rx, line, repl, target_col)
  local spans = find_line_matches(rx, line)
  if #spans == 0 then
    return line, 0
  end
  local parts = {}
  local cursor = 1
  local count = 0
  for _, span in ipairs(spans) do
    local s = span[1] + 1
    local e = span[2]
    if not target_col or s - 1 == target_col then
      if s > cursor then
        table.insert(parts, line:sub(cursor, s - 1))
      end
      table.insert(parts, repl)
      cursor = e + 1
      count = count + 1
      if target_col then
        break
      end
    end
  end
  if count == 0 then
    return line, 0
  end
  if cursor <= #line then
    table.insert(parts, line:sub(cursor))
  end
  return table.concat(parts, ""), count
end

local function get_input_text(win_name)
  local buf = state.bufs[win_name]
  if not valid_buf(buf) then
    return ""
  end
  return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
end

local function set_input_text(win_name, text)
  local buf = state.bufs[win_name]
  if not valid_buf(buf) then
    return
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text or "" })
end

local function clear_editor_highlights()
  if valid_buf(state.source_buf) then
    vim.api.nvim_buf_clear_namespace(state.source_buf, ns_editor, 0, -1)
  end
end

local function stop_timer()
  if state.timer then
    state.timer:stop()
    state.timer:close()
    state.timer = nil
  end
end

function M.close()
  if not state.open then
    return
  end
  state.open = false
  state.search_seq = state.search_seq + 1
  state.file_groups = {}
  state.result_to_row = {}
  state.row_to_result = {}
  state.row_to_file_first = {}
  state.preview_key = nil
  state.preview_src = nil
  state.preview_slice_s = nil
  state.preview_slice_e = nil
  stop_timer()
  clear_editor_highlights()

  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end

  if valid_buf(state.bufs.find) then
    state.last_query = get_input_text("find")
  end
  if valid_buf(state.bufs.replace) then
    state.last_replace = get_input_text("replace")
  end

  vim.cmd("stopinsert")

  for _, key in ipairs({ "header", "find", "replace", "results", "preview" }) do
    if valid_win(state.wins[key]) then
      pcall(vim.api.nvim_win_close, state.wins[key], true)
    end
    state.wins[key] = nil
    state.bufs[key] = nil
  end

  if valid_win(state.source_win) then
    pcall(vim.api.nvim_set_current_win, state.source_win)
  end
end

local function compute_geometry()
  local total_w = math.min(134, math.max(80, math.floor(vim.o.columns * 0.88)))
  local total_h = math.min(38, math.max(19, math.floor(vim.o.lines * 0.82)))
  local start_col = math.max(0, math.floor((vim.o.columns - total_w) / 2))
  local start_row = math.max(1, math.floor((vim.o.lines - total_h) / 2) - 1)
  local has_replace = state.mode == "file" or state.mode == "project"
  local body_offset = has_replace and 10 or 7
  local body_h = math.max(8, total_h - body_offset)
  local left_w = math.floor(total_w * 0.45)
  local right_w = total_w - left_w - 2
  return {
    total_w = total_w,
    total_h = total_h,
    col = start_col,
    row = start_row,
    has_replace = has_replace,
    body_row = start_row + body_offset,
    body_h = body_h,
    left_w = left_w,
    right_w = right_w,
    right_col = start_col + left_w + 2,
  }
end

local function fit_border_text(segments, max_w)
  local limit = math.max(8, (max_w or 40) - 4)
  local chosen = {}
  local cur_len = 2
  for _, seg in ipairs(segments) do
    local sep = #chosen > 0 and 3 or 0
    if cur_len + sep + #seg <= limit then
      table.insert(chosen, seg)
      cur_len = cur_len + sep + #seg
    elseif #chosen == 0 then
      table.insert(chosen, seg:sub(1, math.max(4, limit - 2)))
      break
    end
  end
  return " " .. table.concat(chosen, " | ") .. " "
end

local function win_border_title(max_w)
  if state.mode == "file" then
    return fit_border_text({ "Find in File", "Esc: normal", "Tab: focus", "e: replace" }, max_w)
  elseif state.mode == "project" then
    return fit_border_text({ "Find in Project", "Esc: normal", "Tab: focus", "e: replace" }, max_w)
  elseif state.mode == "rename" then
    local old = state.old_name ~= "" and state.old_name or "?"
    return fit_border_text({ "New Name (" .. old .. ")", "Esc: normal", "i: edit" }, max_w)
  else
    return fit_border_text({ "Filter GoTo / Symbols", "Esc: normal", "Tab: focus" }, max_w)
  end
end

local function replace_border_title(max_w)
  if state.mode == "file" then
    return fit_border_text({ "Replace", "Alt+r: one", "Alt+a: whole file" }, max_w)
  end
  return fit_border_text({ "Replace", "Alt+r / Enter: selected file", "Alt+a: all files" }, max_w)
end

local function results_footer(max_w)
  if state.mode == "file" then
    return fit_border_text({ "Up/Down or j/k: match", "Enter: open" }, max_w)
  elseif state.mode == "project" or state.mode == "rename" or state.mode == "goto" then
    return fit_border_text({ "j/k: match", "Shift+Up/Down: file", "Enter: open" }, max_w)
  end
  return fit_border_text({ "j/k: match", "Enter: open" }, max_w)
end

local function preview_footer(max_w)
  if state.mode == "file" or state.mode == "project" then
    return fit_border_text({ "i: find", "Ctrl+c: close", ":help for guide" }, max_w)
  end
  return fit_border_text({ "i: input", "Ctrl+c: close", ":help for guide" }, max_w)
end

local function render_header()
  local buf = state.bufs.header
  local win = state.wins.header
  if not valid_buf(buf) or not valid_win(win) then
    return
  end

  local width = vim.api.nvim_win_get_width(win)
  local rows = { {}, {} }
  local zones = { {}, {} }
  local cols = { 0, 0 }

  local function add(row_idx, text, hl, action, arg)
    local start_c = cols[row_idx]
    table.insert(rows[row_idx], { text = text, hl = hl })
    cols[row_idx] = start_c + #text
    if action then
      table.insert(zones[row_idx], { s = start_c, e = cols[row_idx], action = action, arg = arg })
    end
  end

  local tabs = {
    { id = "file", label = " 1 File (/) " },
    { id = "project", label = " 2 Project " },
    { id = "rename", label = " 3 Rename (?) " },
    { id = "goto", label = " 4 GoTo (gd) " },
  }
  for _, t in ipairs(tabs) do
    local hl = t.id == state.mode and "SearchMenuTabActive" or "SearchMenuTab"
    add(1, t.label, hl, "mode", t.id)
    add(1, " ", "Normal")
  end

  local status = ""
  if #state.results > 0 then
    status = string.format(" %d/%d ", math.min(state.selected, #state.results), #state.results)
  elseif state.mode == "file" or state.mode == "project" then
    if get_input_text("find") ~= "" then
      status = " 0 results "
    end
  elseif state.mode == "rename" then
    status = string.format(" %d refs ", #state.results)
  else
    status = string.format(" %d items ", #state.results)
  end

  local close_label = " x Close (q) "
  local pad1 = math.max(1, width - cols[1] - #status - #close_label)
  add(1, string.rep(" ", pad1), "Normal")
  add(1, status, "SearchMenuMeta")
  add(1, close_label, "SearchMenuClose", "close")

  if state.mode == "file" or state.mode == "project" then
    add(2, " Aa Case (c) ", state.case_sensitive and "SearchMenuToggleOn" or "SearchMenuToggleOff", "toggle", "case")
    add(2, " ", "Normal")
    add(2, " ab Word (w) ", state.whole_word and "SearchMenuToggleOn" or "SearchMenuToggleOff", "toggle", "word")
    add(2, " ", "Normal")
    add(2, " .* Regex (x) ", state.regex and "SearchMenuToggleOn" or "SearchMenuToggleOff", "toggle", "regex")
    add(2, "  ", "Normal")
    if state.mode == "file" then
      add(2, " Repl 1 (r) ", "SearchMenuAction", "replace_one")
      add(2, " ", "Normal")
      add(2, " Repl All (R) ", "SearchMenuAction", "replace_all")
    else
      add(2, " Repl File (r) ", "SearchMenuAction", "replace_file")
      add(2, " ", "Normal")
      add(2, " Repl All (R) ", "SearchMenuAction", "replace_all")
    end
  elseif state.mode == "rename" then
    add(2, " Apply Rename (Enter) ", "SearchMenuAction", "apply_rename")
    add(2, "  ", "Normal")
    local lsp_name = nil
    if valid_buf(state.source_buf) then
      for _, c in ipairs(vim.lsp.get_clients({ bufnr = state.source_buf })) do
        if c:supports_method("textDocument/rename", state.source_buf) then
          lsp_name = c.name
          break
        end
      end
    end
    local lsp_tag = lsp_name and ("LSP: " .. lsp_name) or "No LSP rename server"
    add(2, lsp_tag, "SearchMenuDim")
  elseif state.mode == "goto" then
    local filters = {
      { id = "all", label = " All (a) " },
      { id = "declaration", label = " Decl (d) " },
      { id = "definition", label = " Def (f) " },
      { id = "references", label = " Refs (u) " },
      { id = "symbols", label = " Sym (s) " },
    }
    for _, f in ipairs(filters) do
      local hl = f.id == state.goto_filter and "SearchMenuToggleOn" or "SearchMenuToggleOff"
      add(2, f.label, hl, "goto_filter", f.id)
      add(2, " ", "Normal")
    end
    add(2, " ", "Normal")
    add(2, " Open (Enter) ", "SearchMenuAction", "open_item")
  end

  local out_lines = {}
  for r = 1, 2 do
    local parts = {}
    for _, s in ipairs(rows[r]) do
      table.insert(parts, s.text)
    end
    out_lines[r] = table.concat(parts, "")
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, out_lines)
  vim.bo[buf].modifiable = false

  vim.api.nvim_buf_clear_namespace(buf, ns_header, 0, -1)
  for r = 1, 2 do
    local c = 0
    for _, s in ipairs(rows[r]) do
      local next_c = c + #s.text
      if s.hl and s.hl ~= "Normal" then
        vim.api.nvim_buf_set_extmark(buf, ns_header, r - 1, c, {
          end_col = next_c,
          hl_group = s.hl,
        })
      end
      c = next_c
    end
  end
  state.header_zones = zones
end

local function update_preview()
  local pwin = state.wins.preview
  local pbuf = state.bufs.preview
  if not valid_win(pwin) or not valid_buf(pbuf) then
    return
  end

  local item = state.results[state.selected]
  if not item then
    state.preview_key = nil
    vim.bo[pbuf].modifiable = true
    vim.api.nvim_buf_set_lines(pbuf, 0, -1, false, { "", "  No result selected" })
    vim.bo[pbuf].modifiable = false
    vim.api.nvim_buf_clear_namespace(pbuf, ns_preview, 0, -1)
    pcall(vim.api.nvim_win_set_config, pwin, { title = " Preview ", title_pos = "left" })
    return
  end

  local target_buf = item.buf
  local lnum = math.max(1, item.lnum or 1)
  local ft = ""
  local title_path = ""
  local lines = {}
  local slice_start = 1
  local cache_id = ""

  if valid_buf(target_buf) then
    local total = vim.api.nvim_buf_line_count(target_buf)
    lnum = math.min(lnum, total)
    local tick = vim.api.nvim_buf_get_changedtick(target_buf)
    ft = vim.bo[target_buf].filetype
    local bname = vim.api.nvim_buf_get_name(target_buf)
    title_path = bname ~= "" and vim.fn.fnamemodify(bname, ":~:.") or "[No Name]"
    if total <= 400 then
      cache_id = "b:" .. target_buf .. ":" .. tick .. ":1:" .. total
      state.preview_slice_s = 1
      if state.preview_key ~= cache_id then
        lines = vim.api.nvim_buf_get_lines(target_buf, 0, -1, false)
      end
    else
      local s = math.max(1, lnum - 120)
      local e = math.min(total, lnum + 120)
      if
        state.preview_src == ("b:" .. target_buf .. ":" .. tick)
        and state.preview_slice_s
        and lnum >= state.preview_slice_s + 15
        and lnum <= state.preview_slice_e - 15
      then
        cache_id = state.preview_key
        slice_start = state.preview_slice_s
      else
        slice_start = s
        cache_id = "b:" .. target_buf .. ":" .. tick .. ":" .. s .. ":" .. e
        state.preview_src = "b:" .. target_buf .. ":" .. tick
        state.preview_slice_s = s
        state.preview_slice_e = e
        lines = vim.api.nvim_buf_get_lines(target_buf, s - 1, e, false)
      end
    end
  elseif item.filepath and vim.fn.filereadable(item.filepath) == 1 then
    title_path = vim.fn.fnamemodify(item.filepath, ":~:.")
    ft = vim.filetype.match({ filename = item.filepath }) or ""
    if
      state.preview_src == ("f:" .. item.filepath)
      and state.preview_slice_s
      and lnum >= state.preview_slice_s
      and lnum <= (state.preview_slice_e or 0)
    then
      cache_id = state.preview_key
      slice_start = state.preview_slice_s
    else
      local all = vim.fn.readfile(item.filepath, "", lnum + 120)
      local s = math.max(1, lnum - 120)
      if lnum <= 240 and #all <= 400 then
        s = 1
        lines = all
      else
        for i = s, #all do
          table.insert(lines, all[i])
        end
      end
      slice_start = s
      state.preview_src = "f:" .. item.filepath
      state.preview_slice_s = s
      state.preview_slice_e = #all
      cache_id = "f:" .. item.filepath .. ":" .. s .. ":" .. #all
    end
  end

  if state.preview_key ~= cache_id then
    state.preview_key = cache_id
    if #lines == 0 then
      lines = { "" }
    end
    vim.bo[pbuf].modifiable = true
    vim.api.nvim_buf_set_lines(pbuf, 0, -1, false, lines)
    vim.bo[pbuf].modifiable = false
    if vim.bo[pbuf].filetype ~= ft then
      vim.bo[pbuf].filetype = ft
    end
    pcall(vim.treesitter.start, pbuf)
  end

  local rel_lnum = math.max(1, math.min(lnum - (state.preview_slice_s or slice_start) + 1, vim.api.nvim_buf_line_count(pbuf)))
  local line_text = vim.api.nvim_buf_get_lines(pbuf, rel_lnum - 1, rel_lnum, false)[1] or ""
  local s_col = math.max(0, math.min(item.col or 0, #line_text))
  local e_col = math.max(s_col, math.min(item.end_col or (s_col + 1), #line_text))

  vim.api.nvim_buf_clear_namespace(pbuf, ns_preview, 0, -1)
  vim.api.nvim_buf_set_extmark(pbuf, ns_preview, rel_lnum - 1, 0, {
    line_hl_group = "SearchMenuCurrent",
  })
  if e_col > s_col then
    vim.api.nvim_buf_set_extmark(pbuf, ns_preview, rel_lnum - 1, s_col, {
      end_col = e_col,
      hl_group = "SearchMenuMatch",
    })
  end

  pcall(vim.api.nvim_win_set_cursor, pwin, { rel_lnum, s_col })
  vim.api.nvim_win_call(pwin, function()
    vim.cmd("normal! zz")
  end)

  pcall(vim.api.nvim_win_set_config, pwin, {
    title = " " .. title_path .. ":" .. lnum .. " ",
    title_pos = "left",
  })

  if state.mode == "file" and valid_win(state.source_win) and valid_buf(state.source_buf) then
    clear_editor_highlights()
    local cur_buf_lines = vim.api.nvim_buf_line_count(state.source_buf)
    local max_marks = math.min(#state.results, 200)
    for idx = 1, max_marks do
      local res = state.results[idx]
      if res.lnum >= 1 and res.lnum <= cur_buf_lines then
        local text_line = vim.api.nvim_buf_get_lines(state.source_buf, res.lnum - 1, res.lnum, false)[1] or ""
        local es = math.max(0, math.min(res.col or 0, #text_line))
        local ee = math.max(es, math.min(res.end_col or es, #text_line))
        if ee > es then
          vim.api.nvim_buf_set_extmark(state.source_buf, ns_editor, res.lnum - 1, es, {
            end_col = ee,
            hl_group = idx == state.selected and "SearchMenuEditorCurrent" or "SearchMenuEditorMatch",
          })
        end
      end
    end
    pcall(vim.api.nvim_win_set_cursor, state.source_win, { lnum, s_col })
  end
end

local function item_filepath(item)
  if item and item.filepath and item.filepath ~= "" then
    return item.filepath
  end
  if valid_buf(state.source_buf) then
    local name = vim.api.nvim_buf_get_name(state.source_buf)
    if name ~= "" then
      return name
    end
  end
  return "[Buffer]"
end

local function group_results_by_file(items)
  local order = {}
  local buckets = {}
  for _, item in ipairs(items) do
    local key = item_filepath(item)
    if not buckets[key] then
      buckets[key] = {}
      table.insert(order, key)
    end
    table.insert(buckets[key], item)
  end
  local grouped = {}
  for _, key in ipairs(order) do
    for _, item in ipairs(buckets[key]) do
      table.insert(grouped, item)
    end
  end
  return grouped
end

local function resolve_file_icon(devicons_ok, devicons, rel)
  if not devicons_ok or not rel or rel == "" then
    return "", nil
  end
  local base = vim.fn.fnamemodify(rel, ":t")
  local ext = vim.fn.fnamemodify(rel, ":e")
  if ext == "" then
    ext = nil
  end
  local ic, hl = devicons.get_icon(base, ext, { default = false })
  if not ic and base:sub(1, 1) == "." and #base > 1 then
    ic, hl = devicons.get_icon(base, base:sub(2), { default = false })
  end
  if not ic then
    ic, hl = devicons.get_icon(base, ext, { default = true })
  end
  if not ic then
    return "", nil
  end
  return ic .. " ", hl
end

local function render_results()
  local rbuf = state.bufs.results
  local rwin = state.wins.results
  if not valid_buf(rbuf) or not valid_win(rwin) then
    return
  end

  state.file_groups = {}
  state.result_to_row = {}
  state.row_to_result = {}
  state.row_to_file_first = {}

  if #state.results == 0 then
    state.selected = 1
    local msg = "  Type to search..."
    if state.mode == "file" or state.mode == "project" then
      if get_input_text("find") ~= "" then
        msg = "  No matches found"
      end
    elseif state.mode == "rename" then
      msg = "  No LSP rename references"
    else
      msg = "  No symbols or locations found"
    end
    vim.bo[rbuf].modifiable = true
    vim.api.nvim_buf_set_lines(rbuf, 0, -1, false, { "", msg })
    vim.bo[rbuf].modifiable = false
    vim.api.nvim_buf_clear_namespace(rbuf, ns_results, 0, -1)
    render_header()
    update_preview()
    return
  end

  if state.mode ~= "file" then
    state.results = group_results_by_file(state.results)
  end

  if state.selected < 1 then
    state.selected = 1
  elseif state.selected > #state.results then
    state.selected = #state.results
  end

  local lines = {}
  local marks = {}
  local devicons_ok, devicons = pcall(require, "nvim-web-devicons")
  local root = get_project_root()

  local function append_match_row(item, idx, indent)
    local tag = item.kind and ("[" .. item.kind .. "] ") or ""
    local prefix = string.format("%s%sL%d:%d  ", indent, tag, item.lnum or 1, (item.col or 0) + 1)
    local meta_end = #prefix
    local raw_text = item.text or ""
    local trimmed_leading = raw_text:match("^%s*") or ""
    local snippet = raw_text:sub(#trimmed_leading + 1):gsub("\r", "")
    table.insert(lines, prefix .. snippet)
    local row = #lines
    state.result_to_row[idx] = row
    state.row_to_result[row] = idx

    local m_start = nil
    local m_end = nil
    if item.col and item.end_col and item.end_col > item.col then
      local rel_s = item.col - #trimmed_leading
      local rel_e = item.end_col - #trimmed_leading
      if rel_e > 0 then
        m_start = meta_end + math.max(0, rel_s)
        m_end = meta_end + math.min(#snippet, rel_e)
      end
    end
    table.insert(marks, { row = row - 1, meta_end = meta_end, ms = m_start, me = m_end })
  end

  if state.mode == "file" then
    table.insert(state.file_groups, {
      filepath = item_filepath(state.results[1]),
      start_idx = 1,
      end_idx = #state.results,
      header_row = nil,
    })
    for i, item in ipairs(state.results) do
      append_match_row(item, i, "")
    end
  else
    local chevron = vim.fn.nr2char(0x25be) .. " "
    local i = 1
    while i <= #state.results do
      local fp = item_filepath(state.results[i])
      local j = i
      while j < #state.results and item_filepath(state.results[j + 1]) == fp do
        j = j + 1
      end
      local rel = fp
      if rel:sub(1, #root + 1) == root .. "/" then
        rel = rel:sub(#root + 2)
      elseif rel ~= "" and rel ~= "[Buffer]" then
        rel = vim.fn.fnamemodify(rel, ":~:.")
      end
      local icon_part, icon_hl = resolve_file_icon(devicons_ok, devicons, rel)
      local count_part = string.format(" (%d)", j - i + 1)
      local hline = chevron .. icon_part .. rel .. count_part
      table.insert(lines, hline)
      local hrow = #lines
      state.row_to_file_first[hrow] = i
      table.insert(state.file_groups, {
        filepath = fp,
        start_idx = i,
        end_idx = j,
        header_row = hrow,
      })
      local icon_s = #chevron
      local icon_e = icon_s + #icon_part
      local cnt_s = #hline - #count_part
      table.insert(marks, {
        row = hrow - 1,
        header = true,
        line_len = #hline,
        icon_s = icon_s,
        icon_e = icon_e,
        icon_hl = icon_hl,
        cnt_s = cnt_s,
        cnt_e = #hline,
      })
      for idx = i, j do
        append_match_row(state.results[idx], idx, "    ")
      end
      i = j + 1
    end
  end

  vim.bo[rbuf].modifiable = true
  vim.api.nvim_buf_set_lines(rbuf, 0, -1, false, lines)
  vim.bo[rbuf].modifiable = false

  vim.api.nvim_buf_clear_namespace(rbuf, ns_results, 0, -1)
  for _, m in ipairs(marks) do
    if m.header then
      vim.api.nvim_buf_set_extmark(rbuf, ns_results, m.row, 0, {
        end_col = m.line_len,
        hl_group = "SearchMenuFileHeader",
        hl_eol = true,
      })
      if m.icon_hl and m.icon_e > m.icon_s then
        vim.api.nvim_buf_set_extmark(rbuf, ns_results, m.row, m.icon_s, {
          end_col = m.icon_e,
          hl_group = m.icon_hl,
        })
      end
      vim.api.nvim_buf_set_extmark(rbuf, ns_results, m.row, m.cnt_s, {
        end_col = m.cnt_e,
        hl_group = "SearchMenuDim",
      })
    else
      if m.meta_end > 0 then
        vim.api.nvim_buf_set_extmark(rbuf, ns_results, m.row, 0, {
          end_col = m.meta_end,
          hl_group = "SearchMenuMeta",
        })
      end
      if m.ms and m.me and m.me > m.ms and m.me <= #lines[m.row + 1] then
        vim.api.nvim_buf_set_extmark(rbuf, ns_results, m.row, m.ms, {
          end_col = m.me,
          hl_group = "SearchMenuMatch",
        })
      end
    end
  end

  local cur_row = state.result_to_row[state.selected] or 1
  pcall(vim.api.nvim_win_set_cursor, rwin, { cur_row, 0 })
  render_header()
  update_preview()
end

local function select_index(idx)
  if #state.results == 0 then
    return
  end
  if idx < 1 then
    idx = #state.results
  elseif idx > #state.results then
    idx = 1
  end
  state.selected = idx
  local rwin = state.wins.results
  local row = state.result_to_row[state.selected] or state.selected
  if valid_win(rwin) then
    pcall(vim.api.nvim_win_set_cursor, rwin, { row, 0 })
    for _, g in ipairs(state.file_groups) do
      if g.start_idx == state.selected and g.header_row then
        vim.api.nvim_win_call(rwin, function()
          local view = vim.fn.winsaveview()
          if view.topline > g.header_row then
            view.topline = g.header_row
            vim.fn.winrestview(view)
          end
        end)
        break
      end
    end
  end
  render_header()
  update_preview()
end

local function jump_file_group(step)
  local n = #state.file_groups
  if n == 0 then
    return
  end
  if n == 1 then
    select_index(step > 0 and 1 or #state.results)
    return
  end
  local cur_g = 1
  for gi, g in ipairs(state.file_groups) do
    if state.selected >= g.start_idx and state.selected <= g.end_idx then
      cur_g = gi
      break
    end
  end
  local next_g = ((cur_g - 1 + step) % n) + 1
  select_index(state.file_groups[next_g].start_idx)
end

local function jump_to_item(item)
  if not item then
    return
  end
  local target_buf = item.buf
  local target_path = item.filepath
  local lnum = item.lnum or 1
  local col = item.col or 0
  local src_win = state.source_win

  M.close()

  local ok_wt, wt = pcall(require, "config.wintabs")
  local win = nil
  if ok_wt and wt.is_editor_win(src_win) then
    vim.api.nvim_set_current_win(src_win)
    win = src_win
  elseif ok_wt then
    win = wt.focus_editor_win()
  else
    win = vim.api.nvim_get_current_win()
  end

  local cur_buf = vim.api.nvim_win_get_buf(win)
  local cur_path = vim.api.nvim_buf_get_name(cur_buf)
  local norm_target = target_path and target_path ~= "" and vim.fs.normalize(vim.fn.fnamemodify(target_path, ":p")) or ""
  local norm_cur = cur_path ~= "" and vim.fs.normalize(vim.fn.fnamemodify(cur_path, ":p")) or ""

  if (valid_buf(target_buf) and target_buf == cur_buf) or (norm_target ~= "" and norm_target == norm_cur) then
    pcall(vim.api.nvim_win_set_cursor, win, { lnum, col })
  elseif target_path and target_path ~= "" then
    local existing = vim.fn.bufnr(target_path)
    if existing > 0 and vim.api.nvim_buf_is_valid(existing) then
      vim.bo[existing].buflisted = true
      vim.api.nvim_win_set_buf(win, existing)
    else
      vim.cmd("edit " .. vim.fn.fnameescape(target_path))
    end
    pcall(vim.api.nvim_win_set_cursor, win, { lnum, col })
  elseif valid_buf(target_buf) then
    vim.api.nvim_win_set_buf(win, target_buf)
    pcall(vim.api.nvim_win_set_cursor, win, { lnum, col })
  end
  vim.cmd("normal! zvzz")
  if ok_wt then
    wt.refresh()
  end
end

local function run_file_search()
  state.results = {}
  clear_editor_highlights()
  if not valid_buf(state.source_buf) then
    render_results()
    return
  end
  local query = get_input_text("find")
  if query == "" then
    render_results()
    return
  end
  local rx = compile_regex(query)
  if not rx then
    render_results()
    return
  end
  local lines = vim.api.nvim_buf_get_lines(state.source_buf, 0, -1, false)
  local filepath = vim.api.nvim_buf_get_name(state.source_buf)
  local cur_lnum = state.source_pos[1] or 1
  local best_idx = 1
  local found_near = false

  for lnum, line in ipairs(lines) do
    local spans = find_line_matches(rx, line)
    for _, span in ipairs(spans) do
      table.insert(state.results, {
        buf = state.source_buf,
        filepath = filepath,
        lnum = lnum,
        col = span[1],
        end_col = span[2],
        text = line,
      })
      if not found_near and lnum >= cur_lnum then
        best_idx = #state.results
        found_near = true
      end
      if #state.results >= 1000 then
        break
      end
    end
    if #state.results >= 1000 then
      break
    end
  end

  state.selected = best_idx
  render_results()
end

local function parse_rg_line(line)
  local file, lnum, col, text = line:match("^(.-):(%d+):(%d+):(.*)$")
  if not file then
    return nil
  end
  return file, tonumber(lnum), math.max(0, tonumber(col) - 1), text
end

local function run_project_search()
  state.search_seq = state.search_seq + 1
  local seq = state.search_seq
  local query = get_input_text("find")
  if query == "" then
    state.results = {}
    render_results()
    return
  end

  local root = get_project_root()
  local rg = find_rg()
  local cmd
  if rg then
    cmd = {
      rg,
      "--vimgrep",
      "--hidden",
      "--no-heading",
      "--color=never",
      "--max-count=150",
      "--max-filesize=1M",
      "--max-columns=300",
      "--max-columns-preview",
      "--glob=!.git",
      "--glob=!.nuxt",
      "--glob=!.output",
      "--glob=!dist",
      "--glob=!build",
      "--glob=!CMakeFiles",
      "--glob=!node_modules",
      "--glob=!*.min.*",
    }
    table.insert(cmd, state.case_sensitive and "--case-sensitive" or "--ignore-case")
    if state.whole_word then
      table.insert(cmd, "--word-regexp")
    end
    if not state.regex then
      table.insert(cmd, "--fixed-strings")
    end
    table.insert(cmd, query)
    table.insert(cmd, root)
  else
    cmd = {
      "grep",
      "-rn",
      "--exclude-dir=.git",
      "--exclude-dir=.nuxt",
      "--exclude-dir=.output",
      "--exclude-dir=dist",
      "--exclude-dir=build",
      "--exclude-dir=CMakeFiles",
      "--exclude-dir=node_modules",
    }
    if not state.case_sensitive then
      table.insert(cmd, "-i")
    end
    if state.whole_word then
      table.insert(cmd, "-w")
    end
    if not state.regex then
      table.insert(cmd, "-F")
    end
    table.insert(cmd, query)
    table.insert(cmd, root)
  end

  local rx = (not rg or state.regex) and compile_regex(query) or nil
  vim.system(cmd, { text = true }, vim.schedule_wrap(function(obj)
    if not state.open or state.mode ~= "project" or seq ~= state.search_seq then
      return
    end
    local items = {}
    if obj.stdout and obj.stdout ~= "" then
      for line in obj.stdout:gmatch("[^\r\n]+") do
        if rg then
          local file, lnum, col, text = parse_rg_line(line)
          if file then
            local end_col = col + #query
            if rx then
              local spans = find_line_matches(rx, text)
              for _, sp in ipairs(spans) do
                if sp[1] == col then
                  end_col = sp[2]
                  break
                end
              end
            end
            table.insert(items, {
              filepath = file,
              lnum = lnum,
              col = col,
              end_col = end_col,
              text = text,
            })
          end
        else
          local file, lnum, text = line:match("^(.-):(%d+):(.*)$")
          if file then
            local col = 0
            local end_col = 0
            if rx then
              local spans = find_line_matches(rx, text)
              if spans[1] then
                col = spans[1][1]
                end_col = spans[1][2]
              end
            end
            table.insert(items, {
              filepath = file,
              lnum = tonumber(lnum),
              col = col,
              end_col = end_col,
              text = text,
            })
          end
        end
        if #items >= 500 then
          break
        end
      end
    end
    state.results = items
    state.selected = 1
    render_results()
  end))
end

local function lsp_clients_for_method(method)
  if not valid_buf(state.source_buf) then
    return {}
  end
  local matched = {}
  for _, c in ipairs(vim.lsp.get_clients({ bufnr = state.source_buf })) do
    if c:supports_method(method, state.source_buf) then
      table.insert(matched, c)
    end
  end
  return matched
end

local function make_pos_params(client)
  local params = vim.lsp.util.make_position_params(state.source_win, client.offset_encoding)
  return params
end

local function parse_locations(result, kind, out)
  if not result then
    return
  end
  local list = vim.islist(result) and result or { result }
  for _, loc in ipairs(list) do
    local uri = loc.uri or loc.targetUri
    local range = loc.range or loc.targetSelectionRange or loc.targetRange
    if uri and range then
      local filepath = vim.uri_to_fname(uri)
      local lnum = (range.start.line or 0) + 1
      local col = range.start.character or 0
      local end_col = range["end"] and range["end"].character or col
      local line_text = ""
      local b = vim.fn.bufnr(filepath)
      if b > 0 and vim.api.nvim_buf_is_loaded(b) then
        line_text = vim.api.nvim_buf_get_lines(b, lnum - 1, lnum, false)[1] or ""
      elseif vim.fn.filereadable(filepath) == 1 then
        line_text = vim.fn.readfile(filepath, "", lnum)[lnum] or ""
      end
      table.insert(out, {
        kind = kind,
        filepath = filepath,
        lnum = lnum,
        col = col,
        end_col = range["end"] and range["end"].line == range.start.line and end_col or (col + 1),
        text = line_text,
      })
    end
  end
end

local function collect_doc_symbols(symbols, filepath, out)
  if not symbols then
    return
  end
  local kind_names = vim.lsp.protocol.SymbolKind or {}
  for _, sym in ipairs(symbols) do
    local range = sym.selectionRange or (sym.location and sym.location.range) or sym.range
    if range then
      local lnum = (range.start.line or 0) + 1
      local col = range.start.character or 0
      local end_col = range["end"] and range["end"].line == range.start.line and range["end"].character or (col + 1)
      local kind_label = kind_names[sym.kind] or "Sym"
      table.insert(out, {
        kind = tostring(kind_label),
        filepath = filepath,
        buf = state.source_buf,
        lnum = lnum,
        col = col,
        end_col = end_col,
        text = sym.name or "",
      })
    end
    if sym.children then
      collect_doc_symbols(sym.children, filepath, out)
    end
  end
end

local function run_rename_preview()
  state.search_seq = state.search_seq + 1
  local seq = state.search_seq
  local clients = lsp_clients_for_method("textDocument/references")
  if #clients == 0 then
    state.results = {}
    render_results()
    return
  end

  local out = {}
  local pending = #clients
  for _, client in ipairs(clients) do
    local params = make_pos_params(client)
    params.context = { includeDeclaration = true }
    client:request("textDocument/references", params, function(err, result)
      vim.schedule(function()
        if not state.open or state.mode ~= "rename" or seq ~= state.search_seq then
          return
        end
        if not err and result then
          parse_locations(result, "Ref", out)
        end
        pending = pending - 1
        if pending == 0 then
          state.results = out
          state.selected = 1
          render_results()
        end
      end)
    end, state.source_buf)
  end
end

local function filter_goto_results(all_items)
  local query = get_input_text("find"):lower()
  local filtered = {}
  for _, item in ipairs(all_items) do
    local ok_filter = state.goto_filter == "all"
      or (state.goto_filter == "declaration" and item.group == "declaration")
      or (state.goto_filter == "definition" and item.group == "definition")
      or (state.goto_filter == "references" and item.group == "references")
      or (state.goto_filter == "symbols" and item.group == "symbols")
    if ok_filter then
      if query == "" then
        table.insert(filtered, item)
      else
        local hay = ((item.kind or "") .. " " .. (item.text or "") .. " " .. (item.filepath or "")):lower()
        if hay:find(query, 1, true) then
          table.insert(filtered, item)
        end
      end
    end
  end
  state.results = filtered
  state.selected = 1
  render_results()
end

local function run_goto_search()
  if state.goto_cache_buf == state.source_buf
    and state.goto_cache_pos
    and state.goto_cache_pos[1] == state.source_pos[1]
    and state.goto_cache_pos[2] == state.source_pos[2]
    and state.goto_cache
  then
    filter_goto_results(state.goto_cache)
    return
  end

  state.search_seq = state.search_seq + 1
  local seq = state.search_seq
  local requests = {}
  local filepath = valid_buf(state.source_buf) and vim.api.nvim_buf_get_name(state.source_buf) or ""

  for _, c in ipairs(lsp_clients_for_method("textDocument/declaration")) do
    table.insert(requests, { client = c, method = "textDocument/declaration", group = "declaration", label = "Decl" })
  end
  for _, c in ipairs(lsp_clients_for_method("textDocument/definition")) do
    table.insert(requests, { client = c, method = "textDocument/definition", group = "definition", label = "Def" })
  end
  for _, c in ipairs(lsp_clients_for_method("textDocument/references")) do
    table.insert(requests, { client = c, method = "textDocument/references", group = "references", label = "Ref" })
  end
  for _, c in ipairs(lsp_clients_for_method("textDocument/documentSymbol")) do
    table.insert(requests, { client = c, method = "textDocument/documentSymbol", group = "symbols", label = "Sym" })
  end

  if #requests == 0 then
    state.goto_cache = {}
    state.results = {}
    render_results()
    return
  end

  local buckets = { declaration = {}, definition = {}, references = {}, symbols = {} }
  local pending = #requests
  for _, req in ipairs(requests) do
    local params
    if req.method == "textDocument/documentSymbol" then
      params = { textDocument = vim.lsp.util.make_text_document_params(state.source_buf) }
    else
      params = make_pos_params(req.client)
      if req.method == "textDocument/references" then
        params.context = { includeDeclaration = true }
      end
    end

    req.client:request(req.method, params, function(err, result)
      vim.schedule(function()
        if not state.open or state.mode ~= "goto" or seq ~= state.search_seq then
          return
        end
        if not err and result then
          local items = {}
          if req.method == "textDocument/documentSymbol" then
            collect_doc_symbols(result, filepath, items)
          else
            parse_locations(result, req.label, items)
          end
          for _, it in ipairs(items) do
            it.group = req.group
            table.insert(buckets[req.group], it)
          end
        end
        pending = pending - 1
        if pending == 0 then
          local merged = {}
          for _, g in ipairs({ "declaration", "definition", "references", "symbols" }) do
            for _, it in ipairs(buckets[g]) do
              table.insert(merged, it)
            end
          end
          state.goto_cache = merged
          state.goto_cache_buf = state.source_buf
          state.goto_cache_pos = { state.source_pos[1], state.source_pos[2] }
          filter_goto_results(merged)
        end
      end)
    end, state.source_buf)
  end
end

local function trigger_search(immediate)
  stop_timer()
  if state.mode == "file" then
    if immediate then
      run_file_search()
    else
      state.timer = vim.uv.new_timer()
      state.timer:start(30, 0, vim.schedule_wrap(function()
        stop_timer()
        if state.open and state.mode == "file" then
          run_file_search()
        end
      end))
    end
  elseif state.mode == "project" then
    if immediate then
      run_project_search()
    else
      state.timer = vim.uv.new_timer()
      state.timer:start(120, 0, vim.schedule_wrap(function()
        stop_timer()
        if state.open and state.mode == "project" then
          run_project_search()
        end
      end))
    end
  elseif state.mode == "rename" then
    render_header()
  elseif state.mode == "goto" then
    run_goto_search()
  end
end

local function replace_current_in_file()
  if state.mode ~= "file" or not valid_buf(state.source_buf) then
    return
  end
  local item = state.results[state.selected]
  if not item then
    return
  end
  local query = get_input_text("find")
  local repl = get_input_text("replace")
  local rx = compile_regex(query)
  if not rx then
    return
  end
  local line = vim.api.nvim_buf_get_lines(state.source_buf, item.lnum - 1, item.lnum, false)[1]
  if not line then
    return
  end
  local updated, count = replace_in_line(rx, line, repl, item.col)
  if count > 0 then
    local prev_idx = state.selected
    vim.api.nvim_buf_set_lines(state.source_buf, item.lnum - 1, item.lnum, false, { updated })
    run_file_search()
    if #state.results > 0 then
      select_index(math.min(prev_idx, #state.results))
    end
  end
end

local function replace_all_in_file()
  if state.mode ~= "file" or not valid_buf(state.source_buf) then
    return
  end
  local query = get_input_text("find")
  local repl = get_input_text("replace")
  local rx = compile_regex(query)
  if not rx then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(state.source_buf, 0, -1, false)
  local new_lines = {}
  local total = 0
  for _, line in ipairs(lines) do
    local updated, count = replace_in_line(rx, line, repl, nil)
    total = total + count
    table.insert(new_lines, updated)
  end
  if total > 0 then
    vim.api.nvim_buf_set_lines(state.source_buf, 0, -1, false, new_lines)
    vim.notify("Replaced " .. total .. " matches in file", vim.log.levels.INFO)
    run_file_search()
  end
end

local function replace_in_project_files(only_selected_file)
  if state.mode ~= "project" then
    return
  end
  local query = get_input_text("find")
  local repl = get_input_text("replace")
  local rx = compile_regex(query)
  if not rx then
    return
  end

  local files = {}
  local seen = {}
  if only_selected_file then
    local item = state.results[state.selected]
    if item and item.filepath then
      files[1] = item.filepath
    end
  else
    for _, item in ipairs(state.results) do
      if item.filepath and not seen[item.filepath] then
        seen[item.filepath] = true
        table.insert(files, item.filepath)
      end
    end
  end

  local total_hits = 0
  local changed_files = 0
  for _, filepath in ipairs(files) do
    local bufnr = vim.fn.bufnr(filepath)
    if bufnr > 0 and vim.api.nvim_buf_is_loaded(bufnr) then
      local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
      local new_lines = {}
      local fcount = 0
      for _, line in ipairs(lines) do
        local updated, count = replace_in_line(rx, line, repl, nil)
        fcount = fcount + count
        table.insert(new_lines, updated)
      end
      if fcount > 0 then
        local was_mod = vim.bo[bufnr].modified
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, new_lines)
        if not was_mod then
          vim.api.nvim_buf_call(bufnr, function()
            vim.cmd("silent write")
          end)
        end
        total_hits = total_hits + fcount
        changed_files = changed_files + 1
      end
    elseif vim.fn.filereadable(filepath) == 1 then
      local lines = vim.fn.readfile(filepath)
      local new_lines = {}
      local fcount = 0
      for _, line in ipairs(lines) do
        local updated, count = replace_in_line(rx, line, repl, nil)
        fcount = fcount + count
        table.insert(new_lines, updated)
      end
      if fcount > 0 then
        vim.fn.writefile(new_lines, filepath)
        total_hits = total_hits + fcount
        changed_files = changed_files + 1
      end
    end
  end

  if total_hits > 0 then
    vim.notify("Replaced " .. total_hits .. " matches across " .. changed_files .. " file(s)", vim.log.levels.INFO)
    run_project_search()
  end
end

local function apply_lsp_rename()
  if state.mode ~= "rename" then
    return
  end
  local new_name = get_input_text("find"):gsub("^%s+", ""):gsub("%s+$", "")
  if new_name == "" or new_name == state.old_name then
    M.close()
    return
  end
  local clients = lsp_clients_for_method("textDocument/rename")
  if #clients == 0 then
    vim.notify("No LSP server with rename support attached", vim.log.levels.WARN)
    return
  end
  local src_win = state.source_win
  local pos = { state.source_pos[1], state.source_pos[2] }
  M.close()
  if valid_win(src_win) then
    vim.api.nvim_set_current_win(src_win)
    pcall(vim.api.nvim_win_set_cursor, src_win, pos)
  end
  vim.lsp.buf.rename(new_name)
end

local function relayout()
  if not state.open then
    return
  end
  local g = compute_geometry()
  if valid_win(state.wins.header) then
    vim.api.nvim_win_set_config(state.wins.header, {
      relative = "editor",
      row = g.row,
      col = g.col,
      width = g.total_w,
      height = 2,
    })
  end
  if valid_win(state.wins.find) then
    vim.api.nvim_win_set_config(state.wins.find, {
      relative = "editor",
      row = g.row + 4,
      col = g.col,
      width = g.total_w,
      height = 1,
      title = win_border_title(g.total_w),
      title_pos = "left",
    })
  end
  if g.has_replace then
    if not valid_win(state.wins.replace) then
      if not valid_buf(state.bufs.replace) then
        state.bufs.replace = make_scratch()
        vim.bo[state.bufs.replace].modifiable = true
        set_input_text("replace", state.last_replace)
        bind_input_keys(state.bufs.replace, "replace")
      end
      state.wins.replace = vim.api.nvim_open_win(state.bufs.replace, false, {
        relative = "editor",
        row = g.row + 7,
        col = g.col,
        width = g.total_w,
        height = 1,
        border = "rounded",
        title = replace_border_title(g.total_w),
        title_pos = "left",
        style = "minimal",
      })
      vim.wo[state.wins.replace].winhighlight = "Normal:Normal,FloatBorder:NeoTreeFloatBorder,FloatTitle:NeoTreeFloatTitle"
    else
      vim.api.nvim_win_set_config(state.wins.replace, {
        relative = "editor",
        row = g.row + 7,
        col = g.col,
        width = g.total_w,
        height = 1,
        title = replace_border_title(g.total_w),
        title_pos = "left",
      })
    end
  elseif valid_win(state.wins.replace) then
    pcall(vim.api.nvim_win_close, state.wins.replace, true)
    state.wins.replace = nil
  end
  if valid_win(state.wins.results) then
    vim.api.nvim_win_set_config(state.wins.results, {
      relative = "editor",
      row = g.body_row,
      col = g.col,
      width = g.left_w,
      height = g.body_h,
      footer = results_footer(g.left_w),
      footer_pos = "left",
    })
  end
  if valid_win(state.wins.preview) then
    vim.api.nvim_win_set_config(state.wins.preview, {
      relative = "editor",
      row = g.body_row,
      col = g.right_col,
      width = g.right_w,
      height = g.body_h,
      footer = preview_footer(g.right_w),
      footer_pos = "left",
    })
  end
end

local function focus_input(win_key, enter_insert)
  local w = state.wins[win_key]
  if not valid_win(w) then
    return
  end
  vim.api.nvim_set_current_win(w)
  if enter_insert then
    vim.cmd("startinsert!")
  end
end

local function switch_mode(new_mode, opts)
  opts = opts or {}
  if state.mode == "file" or state.mode == "project" then
    state.last_query = get_input_text("find")
    state.last_replace = get_input_text("replace")
  end
  state.mode = new_mode
  clear_editor_highlights()
  if opts.goto_filter then
    state.goto_filter = opts.goto_filter
  end
  relayout()
  if new_mode == "rename" then
    local name = state.old_name
    set_input_text("find", name)
    run_rename_preview()
  elseif new_mode == "goto" then
    set_input_text("find", "")
    run_goto_search()
  else
    set_input_text("find", opts.initial_query or state.last_query)
    trigger_search(true)
  end
  render_header()
  if opts.focus_results then
    vim.cmd("stopinsert")
    if valid_win(state.wins.results) then
      vim.api.nvim_set_current_win(state.wins.results)
    end
  elseif opts.keep_normal then
    vim.cmd("stopinsert")
    focus_input("find", false)
  else
    focus_input("find", true)
  end
end

local function handle_header_click_at(pos)
  local line_nr = pos.line or 1
  local col = math.max(0, (pos.column or 1) - 1)
  local row_zones = state.header_zones[line_nr]
  if not row_zones then
    return
  end
  for _, z in ipairs(row_zones) do
    if col >= z.s and col < z.e then
      if z.action == "close" then
        M.close()
      elseif z.action == "mode" then
        switch_mode(z.arg)
      elseif z.action == "open_item" then
        jump_to_item(state.results[state.selected])
      elseif z.action == "toggle" then
        if z.arg == "case" then
          state.case_sensitive = not state.case_sensitive
        elseif z.arg == "word" then
          state.whole_word = not state.whole_word
        elseif z.arg == "regex" then
          state.regex = not state.regex
        end
        trigger_search(true)
      elseif z.action == "replace_one" then
        replace_current_in_file()
      elseif z.action == "replace_all" then
        if state.mode == "file" then
          replace_all_in_file()
        else
          replace_in_project_files(false)
        end
      elseif z.action == "replace_file" then
        replace_in_project_files(true)
      elseif z.action == "apply_rename" then
        apply_lsp_rename()
      elseif z.action == "goto_filter" then
        state.goto_filter = z.arg
        if state.goto_cache then
          filter_goto_results(state.goto_cache)
        else
          run_goto_search()
        end
      end
      return
    end
  end
end

local function handle_menu_mouse(is_double)
  local pos = vim.fn.getmousepos()
  if pos.winid == state.wins.header then
    handle_header_click_at(pos)
    return
  end
  if pos.winid == state.wins.results then
    vim.cmd("stopinsert")
    if valid_win(state.wins.results) then
      vim.api.nvim_set_current_win(state.wins.results)
    end
    local target_idx = state.row_to_result[pos.line] or state.row_to_file_first[pos.line]
    if target_idx then
      select_index(target_idx)
      if is_double then
        if state.mode == "rename" then
          apply_lsp_rename()
        else
          jump_to_item(state.results[state.selected])
        end
      end
    end
    return
  end
  if pos.winid == state.wins.find or pos.winid == state.wins.replace then
    local target = pos.winid == state.wins.replace and "replace" or "find"
    if vim.api.nvim_get_current_win() ~= pos.winid then
      focus_input(target, true)
    elseif pos.line >= 1 and pos.column >= 1 then
      pcall(vim.api.nvim_win_set_cursor, pos.winid, { pos.line, math.max(0, pos.column - 1) })
    end
    return
  end
  if pos.winid == state.wins.preview then
    vim.cmd("stopinsert")
    if valid_win(state.wins.preview) then
      vim.api.nvim_set_current_win(state.wins.preview)
      if pos.line >= 1 and pos.column >= 1 then
        pcall(vim.api.nvim_win_set_cursor, pos.winid, { pos.line, math.max(0, pos.column - 1) })
      end
    end
    return
  end
  if pos.winid and vim.api.nvim_win_is_valid(pos.winid) then
    vim.cmd("stopinsert")
    pcall(vim.api.nvim_set_current_win, pos.winid)
  end
end

local function cycle_focus(step)
  local order = { "find" }
  if valid_win(state.wins.replace) then
    table.insert(order, "replace")
  end
  table.insert(order, "results")
  local cur = vim.api.nvim_get_current_win()
  local idx = 1
  for i, k in ipairs(order) do
    if state.wins[k] == cur then
      idx = i
      break
    end
  end
  local next_key = order[((idx - 1 + step) % #order) + 1]
  if next_key == "results" then
    vim.cmd("stopinsert")
    if valid_win(state.wins.results) then
      vim.api.nvim_set_current_win(state.wins.results)
    end
  else
    focus_input(next_key, true)
  end
end

local function bind_common_normal_keys(buf, insert_target)
  local opts = { buffer = buf, nowait = true }
  vim.keymap.set("n", "q", M.close, opts)
  vim.keymap.set("n", "/", M.close, opts)
  vim.keymap.set({ "i", "n" }, "<C-c>", M.close, opts)
  vim.keymap.set("n", "<Esc>", "<Nop>", opts)
  vim.keymap.set("n", "<Tab>", function()
    cycle_focus(1)
  end, opts)
  vim.keymap.set("n", "<S-Tab>", function()
    cycle_focus(-1)
  end, opts)
  vim.keymap.set("n", "i", function()
    focus_input(insert_target or "find", true)
  end, opts)
  vim.keymap.set("n", "e", function()
    if state.mode == "file" or state.mode == "project" then
      focus_input("replace", true)
    end
  end, opts)
  vim.keymap.set("n", "f", function()
    if state.mode == "goto" then
      state.goto_filter = "definition"
      if state.goto_cache then
        filter_goto_results(state.goto_cache)
      else
        run_goto_search()
      end
    else
      focus_input("find", true)
    end
  end, opts)
  vim.keymap.set("n", "a", function()
    if state.mode == "goto" then
      state.goto_filter = "all"
      if state.goto_cache then
        filter_goto_results(state.goto_cache)
      else
        run_goto_search()
      end
    end
  end, opts)
  vim.keymap.set("n", "d", function()
    if state.mode == "goto" then
      state.goto_filter = "declaration"
      if state.goto_cache then
        filter_goto_results(state.goto_cache)
      else
        run_goto_search()
      end
    end
  end, opts)
  vim.keymap.set("n", "u", function()
    if state.mode == "goto" then
      state.goto_filter = "references"
      if state.goto_cache then
        filter_goto_results(state.goto_cache)
      else
        run_goto_search()
      end
    end
  end, opts)
  vim.keymap.set("n", "s", function()
    if state.mode == "goto" then
      state.goto_filter = "symbols"
      if state.goto_cache then
        filter_goto_results(state.goto_cache)
      else
        run_goto_search()
      end
    end
  end, opts)
  vim.keymap.set("n", "1", function()
    switch_mode("file", { keep_normal = true })
  end, opts)
  vim.keymap.set("n", "2", function()
    switch_mode("project", { keep_normal = true })
  end, opts)
  vim.keymap.set("n", "3", function()
    switch_mode("rename", { keep_normal = true })
  end, opts)
  vim.keymap.set("n", "4", function()
    switch_mode("goto", { keep_normal = true })
  end, opts)
  vim.keymap.set("n", "c", function()
    state.case_sensitive = not state.case_sensitive
    trigger_search(true)
  end, opts)
  vim.keymap.set("n", "w", function()
    state.whole_word = not state.whole_word
    trigger_search(true)
  end, opts)
  vim.keymap.set("n", "x", function()
    state.regex = not state.regex
    trigger_search(true)
  end, opts)
  vim.keymap.set("n", "r", function()
    if state.mode == "file" then
      replace_current_in_file()
    elseif state.mode == "project" then
      replace_in_project_files(true)
    elseif state.mode == "rename" then
      apply_lsp_rename()
    else
      focus_input("replace", true)
    end
  end, opts)
  vim.keymap.set({ "n", "i" }, "<S-Down>", function()
    jump_file_group(1)
  end, opts)
  vim.keymap.set({ "n", "i" }, "<S-Up>", function()
    jump_file_group(-1)
  end, opts)
  vim.keymap.set({ "n", "i" }, "<LeftMouse>", function()
    handle_menu_mouse(false)
  end, opts)
  vim.keymap.set({ "n", "i" }, "<2-LeftMouse>", function()
    handle_menu_mouse(true)
  end, opts)
  vim.keymap.set({ "n", "i" }, "<3-LeftMouse>", function()
    handle_menu_mouse(false)
  end, opts)
  vim.keymap.set({ "n", "i" }, "<4-LeftMouse>", function()
    handle_menu_mouse(false)
  end, opts)
  vim.keymap.set("n", "R", function()
    if state.mode == "file" then
      replace_all_in_file()
    elseif state.mode == "project" then
      replace_in_project_files(false)
    elseif state.mode == "rename" then
      apply_lsp_rename()
    end
  end, opts)
end

bind_input_keys = function(buf, key_name)
  local opts = { buffer = buf, nowait = true }
  bind_common_normal_keys(buf, key_name)
  vim.keymap.set("i", "<Tab>", function()
    cycle_focus(1)
  end, opts)
  vim.keymap.set("i", "<S-Tab>", function()
    cycle_focus(-1)
  end, opts)
  vim.keymap.set({ "i", "n" }, "<Down>", function()
    select_index(state.selected + 1)
  end, opts)
  vim.keymap.set({ "i", "n" }, "<Up>", function()
    select_index(state.selected - 1)
  end, opts)
  vim.keymap.set("i", "<C-n>", function()
    select_index(state.selected + 1)
  end, opts)
  vim.keymap.set("i", "<C-p>", function()
    select_index(state.selected - 1)
  end, opts)
  vim.keymap.set({ "i", "n" }, "<CR>", function()
    if state.mode == "rename" then
      apply_lsp_rename()
    elseif state.mode == "file" and key_name == "replace" then
      replace_current_in_file()
    elseif state.mode == "project" and key_name == "replace" then
      replace_in_project_files(true)
    else
      jump_to_item(state.results[state.selected])
    end
  end, opts)
  vim.keymap.set({ "i", "n" }, "<M-r>", function()
    if state.mode == "file" then
      replace_current_in_file()
    elseif state.mode == "project" then
      replace_in_project_files(true)
    end
  end, opts)
  vim.keymap.set({ "i", "n" }, "<M-a>", function()
    if state.mode == "file" then
      replace_all_in_file()
    elseif state.mode == "project" then
      replace_in_project_files(false)
    elseif state.mode == "rename" then
      apply_lsp_rename()
    end
  end, opts)

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = state.augroup,
    buffer = buf,
    callback = function()
      if state.open and key_name == "find" then
        trigger_search(false)
      end
    end,
  })
end

local function bind_nav_keys(buf)
  bind_common_normal_keys(buf, "find")
  local opts = { buffer = buf, nowait = true }
  vim.keymap.set("n", "<S-Right>", function()
    jump_file_group(1)
  end, opts)
  vim.keymap.set("n", "<S-Left>", function()
    jump_file_group(-1)
  end, opts)
end

local function get_visual_text()
  local m = vim.fn.mode()
  if m ~= "v" and m ~= "V" and m ~= "\22" then
    return nil
  end
  local s = vim.fn.getpos("v")
  local e = vim.fn.getpos(".")
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  if s[2] ~= e[2] then
    return nil
  end
  local line = vim.api.nvim_buf_get_lines(0, s[2] - 1, s[2], false)[1] or ""
  local c1, c2 = s[3], e[3]
  if c1 > c2 then
    c1, c2 = c2, c1
  end
  local sub = line:sub(c1, c2)
  if sub == "" then
    return nil
  end
  return sub
end

function M.open(mode, opts)
  opts = opts or {}
  if state.open then
    if mode and mode ~= state.mode then
      switch_mode(mode, opts)
      return
    end
    M.close()
    return
  end

  local visual_text = opts.visual and get_visual_text() or nil

  local ok_wt, wt = pcall(require, "config.wintabs")
  local src_win = vim.api.nvim_get_current_win()
  if ok_wt and not wt.is_editor_win(src_win) then
    src_win = wt.focus_editor_win()
  end

  state.source_win = src_win
  state.source_buf = vim.api.nvim_win_get_buf(src_win)
  state.source_pos = vim.api.nvim_win_get_cursor(src_win)
  state.old_name = vim.fn.expand("<cword>")
  state.goto_cache = nil
  state.goto_cache_buf = nil
  state.goto_cache_pos = nil
  state.mode = mode or "file"
  if opts.goto_filter then
    state.goto_filter = opts.goto_filter
  end

  setup_highlights()
  state.augroup = vim.api.nvim_create_augroup("search_menu_ui", { clear = true })

  local g = compute_geometry()
  local float_hl = "Normal:Normal,FloatBorder:NeoTreeFloatBorder,FloatTitle:NeoTreeFloatTitle"

  state.bufs.header = make_scratch()
  state.bufs.find = make_scratch()
  state.bufs.replace = make_scratch()
  state.bufs.results = make_scratch()
  state.bufs.preview = make_scratch()

  vim.bo[state.bufs.find].modifiable = true
  vim.bo[state.bufs.replace].modifiable = true
  set_input_text("replace", state.last_replace)

  state.wins.header = vim.api.nvim_open_win(state.bufs.header, false, {
    relative = "editor",
    row = g.row,
    col = g.col,
    width = g.total_w,
    height = 2,
    border = "rounded",
    title = " Search / Replace / Rename / GoTo ",
    title_pos = "center",
    style = "minimal",
  })
  vim.wo[state.wins.header].winhighlight = float_hl

  state.wins.find = vim.api.nvim_open_win(state.bufs.find, true, {
    relative = "editor",
    row = g.row + 4,
    col = g.col,
    width = g.total_w,
    height = 1,
    border = "rounded",
    title = win_border_title(g.total_w),
    title_pos = "left",
    style = "minimal",
  })
  vim.wo[state.wins.find].winhighlight = float_hl

  if g.has_replace then
    state.wins.replace = vim.api.nvim_open_win(state.bufs.replace, false, {
      relative = "editor",
      row = g.row + 7,
      col = g.col,
      width = g.total_w,
      height = 1,
      border = "rounded",
      title = replace_border_title(g.total_w),
      title_pos = "left",
      style = "minimal",
    })
    vim.wo[state.wins.replace].winhighlight = float_hl
  end

  state.wins.results = vim.api.nvim_open_win(state.bufs.results, false, {
    relative = "editor",
    row = g.body_row,
    col = g.col,
    width = g.left_w,
    height = g.body_h,
    border = "rounded",
    title = " Results ",
    title_pos = "left",
    footer = results_footer(g.left_w),
    footer_pos = "left",
    style = "minimal",
  })
  vim.wo[state.wins.results].cursorline = true
  vim.wo[state.wins.results].wrap = false
  vim.wo[state.wins.results].winhighlight = float_hl

  state.wins.preview = vim.api.nvim_open_win(state.bufs.preview, false, {
    relative = "editor",
    row = g.body_row,
    col = g.right_col,
    width = g.right_w,
    height = g.body_h,
    border = "rounded",
    title = " Preview ",
    title_pos = "left",
    footer = preview_footer(g.right_w),
    footer_pos = "left",
    style = "minimal",
  })
  vim.wo[state.wins.preview].number = true
  vim.wo[state.wins.preview].cursorline = true
  vim.wo[state.wins.preview].wrap = false
  vim.wo[state.wins.preview].foldenable = false
  vim.wo[state.wins.preview].winhighlight = float_hl

  state.open = true

  bind_input_keys(state.bufs.find, "find")
  bind_input_keys(state.bufs.replace, "replace")
  bind_nav_keys(state.bufs.header)
  bind_nav_keys(state.bufs.results)
  bind_nav_keys(state.bufs.preview)

  vim.keymap.set("n", "<CR>", function()
    if state.mode == "rename" then
      apply_lsp_rename()
    else
      jump_to_item(state.results[state.selected])
    end
  end, { buffer = state.bufs.results, nowait = true })

  vim.api.nvim_create_autocmd("CursorMoved", {
    group = state.augroup,
    buffer = state.bufs.results,
    callback = function()
      if not state.open or #state.results == 0 then
        return
      end
      local row = vim.api.nvim_win_get_cursor(state.wins.results)[1]
      local mapped = state.row_to_result[row] or state.row_to_file_first[row]
      if mapped and mapped ~= state.selected then
        state.selected = mapped
        render_header()
        update_preview()
      end
    end,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = state.augroup,
    callback = function(args)
      local closed = tonumber(args.match)
      if not closed or not state.open then
        return
      end
      if
        closed == state.wins.header
        or closed == state.wins.find
        or closed == state.wins.results
        or closed == state.wins.preview
      then
        vim.schedule(M.close)
      end
    end,
  })

  local initial = visual_text or opts.initial_query
  if state.mode == "rename" then
    set_input_text("find", state.old_name)
    run_rename_preview()
  elseif state.mode == "goto" then
    set_input_text("find", initial or "")
    run_goto_search()
  else
    set_input_text("find", initial or state.last_query)
    trigger_search(true)
  end

  render_header()
  focus_input("find", not opts.focus_results)
  if opts.focus_results and valid_win(state.wins.results) then
    vim.cmd("stopinsert")
    vim.api.nvim_set_current_win(state.wins.results)
  end
end

function M.toggle(mode, opts)
  if state.open then
    M.close()
  else
    M.open(mode, opts)
  end
end

function M.setup()
  setup_highlights()

  vim.keymap.set("n", "/", function()
    M.toggle("file")
  end, { desc = "Toggle search and replace menu" })

  vim.keymap.set("x", "/", function()
    M.open("file", { visual = true })
  end, { desc = "Search selection in menu" })

  vim.keymap.set("n", "?", function()
    M.open("rename")
  end, { desc = "Smart LSP rename symbol" })

  vim.keymap.set("n", "<S-/>", function()
    M.open("rename")
  end, { desc = "Smart LSP rename symbol" })

  vim.keymap.set("n", "gd", function()
    M.open("goto", { goto_filter = "all", focus_results = true })
  end, { desc = "GoTo declaration / definition / references" })

  vim.keymap.set("n", "gD", function()
    M.open("goto", { goto_filter = "declaration", focus_results = true })
  end, { desc = "GoTo declaration" })

  for _, lhs in ipairs({ "grn", "grr", "gri", "grt", "gO" }) do
    pcall(vim.keymap.del, "n", lhs)
  end
  for _, lhs in ipairs({ "*", "#", "g*", "g#" }) do
    vim.keymap.set("n", lhs, "<Nop>", { desc = "Disabled legacy search" })
  end
end

return M
