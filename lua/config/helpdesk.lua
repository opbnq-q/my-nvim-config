local M = {}

local state = {
  header_win = nil,
  header_buf = nil,
  toc_win = nil,
  toc_buf = nil,
  content_win = nil,
  content_buf = nil,
  chapters = {},
  toc_line_map = {},
  chapter_toc_line = {},
  current_chapter = 1,
  search_hits = nil,
  buttons = {},
  closing = false,
}

local function format_name(name)
  return (name:gsub("%.md$", ""):gsub("%-", " "))
end

local function scan_helpdesk()
  local root = vim.fn.stdpath("config") .. "/helpdesk"
  local chapters = {}
  local toc_lines = {}
  local toc_line_map = {}
  local chapter_toc_line = {}

  if vim.fn.isdirectory(root) == 0 then
    return chapters, { "helpdesk directory not found" }, toc_line_map, chapter_toc_line
  end

  local readme = root .. "/README.md"
  if vim.uv.fs_stat(readme) then
    local idx = #chapters + 1
    chapters[idx] = {
      title = "Helpdesk",
      section = "Helpdesk",
      path = readme,
      rel = "README.md",
    }
    table.insert(toc_lines, "Helpdesk")
    toc_line_map[#toc_lines] = idx
    chapter_toc_line[idx] = #toc_lines
  end

  local dirs = {}
  for name, kind in vim.fs.dir(root) do
    if kind == "directory" then
      table.insert(dirs, name)
    end
  end
  table.sort(dirs)

  for _, dir in ipairs(dirs) do
    local section = format_name(dir)
    table.insert(toc_lines, "")
    table.insert(toc_lines, section)

    local dir_path = root .. "/" .. dir
    local files = {}
    for fname, fkind in vim.fs.dir(dir_path) do
      if fkind == "file" and fname:sub(-3) == ".md" then
        table.insert(files, fname)
      end
    end
    table.sort(files)

    for _, fname in ipairs(files) do
      local idx = #chapters + 1
      local title = format_name(fname)
      chapters[idx] = {
        title = title,
        section = section,
        path = dir_path .. "/" .. fname,
        rel = dir .. "/" .. fname,
      }
      table.insert(toc_lines, "  " .. title)
      toc_line_map[#toc_lines] = idx
      chapter_toc_line[idx] = #toc_lines
    end
  end

  return chapters, toc_lines, toc_line_map, chapter_toc_line
end

local function is_valid_win(win)
  return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function is_valid_buf(buf)
  return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

function M.close()
  if state.closing then
    return
  end
  state.closing = true
  for _, win in ipairs({ state.header_win, state.toc_win, state.content_win }) do
    if is_valid_win(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
  end
  state.header_win = nil
  state.header_buf = nil
  state.toc_win = nil
  state.toc_buf = nil
  state.content_win = nil
  state.content_buf = nil
  state.search_hits = nil
  state.closing = false
end

local function set_content(lines, title, jump_line)
  if not is_valid_buf(state.content_buf) then
    return
  end
  vim.bo[state.content_buf].readonly = false
  vim.bo[state.content_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.content_buf, 0, -1, false, lines)
  vim.bo[state.content_buf].modifiable = false
  vim.bo[state.content_buf].readonly = true

  if is_valid_win(state.content_win) then
    vim.api.nvim_win_set_config(state.content_win, {
      title = " " .. title .. " ",
      title_pos = "center",
    })
    local target = jump_line or 1
    if target > #lines then
      target = 1
    end
    vim.api.nvim_win_set_cursor(state.content_win, { target, 0 })
    pcall(function()
      require("render-markdown").render({
        buf = state.content_buf,
        win = state.content_win,
        config = {
          anti_conceal = { enabled = false },
          win_options = {
            concealcursor = { rendered = "nvic" },
          },
        },
      })
    end)
  end
end

local function open_chapter(idx, jump_line)
  local chapter = state.chapters[idx]
  if not chapter then
    return
  end
  state.current_chapter = idx
  state.search_hits = nil

  local lines = vim.fn.readfile(chapter.path)
  local title = chapter.section == chapter.title and chapter.title or (chapter.section .. " / " .. chapter.title)
  set_content(lines, title, jump_line)

  local toc_line = state.chapter_toc_line[idx]
  if toc_line and is_valid_win(state.toc_win) then
    vim.api.nvim_win_set_cursor(state.toc_win, { toc_line, 0 })
  end
end

local function open_by_rel(rel_path)
  local clean = rel_path:gsub("^%./", "")
  for idx, ch in ipairs(state.chapters) do
    if ch.rel == clean then
      open_chapter(idx)
      return true
    end
  end
  return false
end

function M.search()
  vim.ui.input({ prompt = "Helpdesk search: " }, function(query)
    if not query or query == "" then
      return
    end
    local q = query:lower()
    local hits = {}
    local lines = {
      "# Search: `" .. query .. "`",
      "",
    }

    for idx, ch in ipairs(state.chapters) do
      local file_lines = vim.fn.readfile(ch.path)
      local label = ch.section == ch.title and ch.title or (ch.section .. " / " .. ch.title)
      for lnum, line in ipairs(file_lines) do
        if line:lower():find(q, 1, true) then
          local preview = vim.trim(line):gsub("`", "'")
          if #preview > 90 then
            preview = preview:sub(1, 87) .. "..."
          end
          table.insert(lines, string.format("- **%s** (L%d): `%s`", label, lnum, preview))
          hits[#lines] = { chapter = idx, line = lnum }
        end
      end
    end

    if next(hits) == nil then
      table.insert(lines, "No matches found.")
    else
      table.insert(lines, 3, "Matches: **" .. tostring(#lines - 2) .. "** (press Enter on a line to open)")
      table.insert(lines, 4, "")
      local shifted = {}
      for k, v in pairs(hits) do
        shifted[k + 2] = v
      end
      hits = shifted
    end

    state.search_hits = hits
    local first_hit = next(hits) and 5 or 1
    set_content(lines, "Search: " .. query, first_hit)
    if is_valid_win(state.content_win) then
      vim.api.nvim_set_current_win(state.content_win)
    end
  end)
end

local function render_header()
  if not is_valid_buf(state.header_buf) then
    return
  end
  local close_label = "[ x Close ]"
  local search_label = "[ / Search ]"
  local toc_label = "[ Contents ]"
  local hint = "q: close   Tab: switch pane   /: search   [/]: prev/next"
  local text = "  " .. close_label .. "   " .. search_label .. "   " .. toc_label .. "     " .. hint

  vim.bo[state.header_buf].readonly = false
  vim.bo[state.header_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.header_buf, 0, -1, false, { text })
  vim.bo[state.header_buf].modifiable = false
  vim.bo[state.header_buf].readonly = true

  local c1, c2 = text:find(close_label, 1, true)
  local s1, s2 = text:find(search_label, 1, true)
  local t1, t2 = text:find(toc_label, 1, true)

  state.buttons = {
    close = { c1, c2 },
    search = { s1, s2 },
    toc = { t1, t2 },
  }

  local ns = vim.api.nvim_create_namespace("helpdesk_header")
  vim.api.nvim_buf_clear_namespace(state.header_buf, ns, 0, -1)
  vim.api.nvim_buf_set_extmark(state.header_buf, ns, 0, c1 - 1, { end_col = c2, hl_group = "DiagnosticError" })
  vim.api.nvim_buf_set_extmark(state.header_buf, ns, 0, s1 - 1, { end_col = s2, hl_group = "DiagnosticInfo" })
  vim.api.nvim_buf_set_extmark(state.header_buf, ns, 0, t1 - 1, { end_col = t2, hl_group = "DiagnosticHint" })
  vim.api.nvim_buf_set_extmark(state.header_buf, ns, 0, t2, { end_col = #text, hl_group = "Comment" })
end

local function activate_header_col(col)
  local b = state.buttons
  if b.close and col >= b.close[1] and col <= b.close[2] then
    M.close()
  elseif b.search and col >= b.search[1] and col <= b.search[2] then
    M.search()
  elseif b.toc and col >= b.toc[1] and col <= b.toc[2] then
    open_chapter(1)
    if is_valid_win(state.toc_win) then
      vim.api.nvim_set_current_win(state.toc_win)
    end
  end
end

local function handle_content_activate()
  if not is_valid_win(state.content_win) then
    return
  end
  local line_nr = vim.api.nvim_win_get_cursor(state.content_win)[1]
  if state.search_hits and state.search_hits[line_nr] then
    local hit = state.search_hits[line_nr]
    open_chapter(hit.chapter, hit.line)
    return
  end
  local line = vim.api.nvim_buf_get_lines(state.content_buf, line_nr - 1, line_nr, false)[1] or ""
  local link = line:match("%(([^%)]+%.md)%)")
  if link then
    if not open_by_rel(link) then
      local cur = state.chapters[state.current_chapter]
      if cur then
        local dir = cur.rel:match("^(.-)/[^/]+$")
        if dir then
          open_by_rel(dir .. "/" .. link)
        end
      end
    end
  end
end

local function setup_keymaps()
  local all_bufs = { state.header_buf, state.toc_buf, state.content_buf }
  for _, buf in ipairs(all_bufs) do
    vim.keymap.set("n", "q", M.close, { buffer = buf, nowait = true })
    vim.keymap.set("n", "<Esc>", M.close, { buffer = buf, nowait = true })
    vim.keymap.set("n", "/", M.search, { buffer = buf, nowait = true })
  end

  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.header_win then
      activate_header_col(pos.column)
    end
  end, { buffer = state.header_buf, nowait = true })

  vim.keymap.set("n", "<CR>", function()
    local col = vim.api.nvim_win_get_cursor(state.header_win)[2] + 1
    activate_header_col(col)
  end, { buffer = state.header_buf, nowait = true })

  vim.keymap.set("n", "<Tab>", function()
    if is_valid_win(state.content_win) then
      vim.api.nvim_set_current_win(state.content_win)
    end
  end, { buffer = state.toc_buf, nowait = true })

  vim.keymap.set("n", "<Tab>", function()
    if is_valid_win(state.toc_win) then
      vim.api.nvim_set_current_win(state.toc_win)
    end
  end, { buffer = state.content_buf, nowait = true })

  vim.keymap.set("n", "<CR>", function()
    local lnum = vim.api.nvim_win_get_cursor(state.toc_win)[1]
    local idx = state.toc_line_map[lnum]
    if idx then
      open_chapter(idx)
      if is_valid_win(state.content_win) then
        vim.api.nvim_set_current_win(state.content_win)
      end
    end
  end, { buffer = state.toc_buf, nowait = true })

  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.header_win then
      activate_header_col(pos.column)
      return
    end
    if pos.winid == state.toc_win and pos.line > 0 then
      vim.api.nvim_win_set_cursor(state.toc_win, { pos.line, 0 })
      local idx = state.toc_line_map[pos.line]
      if idx then
        open_chapter(idx)
      end
    end
  end, { buffer = state.toc_buf, nowait = true })

  vim.keymap.set("n", "<CR>", handle_content_activate, { buffer = state.content_buf, nowait = true })

  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid == state.header_win then
      activate_header_col(pos.column)
      return
    end
    if pos.winid == state.content_win and pos.line > 0 then
      vim.api.nvim_win_set_cursor(state.content_win, { pos.line, 0 })
      handle_content_activate()
    end
  end, { buffer = state.content_buf, nowait = true })

  vim.keymap.set("n", "]", function()
    if state.current_chapter < #state.chapters then
      open_chapter(state.current_chapter + 1)
    end
  end, { buffer = state.content_buf, nowait = true })

  vim.keymap.set("n", "[", function()
    if state.current_chapter > 1 then
      open_chapter(state.current_chapter - 1)
    end
  end, { buffer = state.content_buf, nowait = true })

  vim.keymap.set("n", "<BS>", function()
    if state.search_hits then
      open_chapter(state.current_chapter)
    end
  end, { buffer = state.content_buf, nowait = true })
end

local function highlight_toc(toc_lines)
  if not is_valid_buf(state.toc_buf) then
    return
  end
  local ns = vim.api.nvim_create_namespace("helpdesk_toc")
  vim.api.nvim_buf_clear_namespace(state.toc_buf, ns, 0, -1)
  for lnum, line in ipairs(toc_lines) do
    if line ~= "" and not state.toc_line_map[lnum] then
      vim.api.nvim_buf_set_extmark(state.toc_buf, ns, lnum - 1, 0, {
        end_col = #line,
        hl_group = "Title",
      })
    end
  end
end

local function create_scratch_buf(ft)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  if ft then
    vim.bo[buf].filetype = ft
  end
  return buf
end

function M.open()
  if is_valid_win(state.content_win) then
    M.close()
  end

  local chapters, toc_lines, toc_line_map, chapter_toc_line = scan_helpdesk()
  state.chapters = chapters
  state.toc_line_map = toc_line_map
  state.chapter_toc_line = chapter_toc_line
  state.current_chapter = 1
  state.search_hits = nil

  local total_w = math.max(60, math.min(vim.o.columns - 4, math.floor(vim.o.columns * 0.86)))
  local total_h = math.max(18, math.min(vim.o.lines - 4, math.floor(vim.o.lines * 0.82)))
  local start_row = math.floor((vim.o.lines - total_h) / 2)
  local start_col = math.floor((vim.o.columns - total_w) / 2)
  local toc_w = math.max(26, math.floor(total_w * 0.30))
  local content_w = total_w - toc_w - 2
  local body_h = total_h - 3

  state.header_buf = create_scratch_buf(nil)
  state.toc_buf = create_scratch_buf(nil)
  state.content_buf = create_scratch_buf(nil)

  vim.bo[state.toc_buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.toc_buf, 0, -1, false, toc_lines)
  vim.bo[state.toc_buf].modifiable = false
  vim.bo[state.toc_buf].readonly = true

  state.header_win = vim.api.nvim_open_win(state.header_buf, false, {
    relative = "editor",
    row = start_row,
    col = start_col,
    width = total_w,
    height = 1,
    style = "minimal",
    border = "rounded",
    title = " Helpdesk ",
    title_pos = "center",
  })

  state.toc_win = vim.api.nvim_open_win(state.toc_buf, true, {
    relative = "editor",
    row = start_row + 3,
    col = start_col,
    width = toc_w,
    height = body_h,
    style = "minimal",
    border = "rounded",
    title = " Contents ",
    title_pos = "center",
  })

  state.content_win = vim.api.nvim_open_win(state.content_buf, false, {
    relative = "editor",
    row = start_row + 3,
    col = start_col + toc_w + 2,
    width = content_w,
    height = body_h,
    style = "minimal",
    border = "rounded",
    title = " Helpdesk ",
    title_pos = "center",
  })

  vim.wo[state.toc_win].cursorline = true
  vim.wo[state.toc_win].wrap = false
  vim.wo[state.content_win].wrap = true
  vim.wo[state.content_win].linebreak = true
  vim.wo[state.content_win].conceallevel = 3
  vim.wo[state.content_win].concealcursor = "nvic"

  pcall(function()
    require("render-markdown.state").get(state.content_buf, {
      anti_conceal = { enabled = false },
      win_options = {
        concealcursor = { rendered = "nvic" },
      },
    })
  end)
  vim.bo[state.content_buf].filetype = "markdown"

  render_header()
  highlight_toc(toc_lines)
  setup_keymaps()
  open_chapter(1)

  vim.api.nvim_create_autocmd("WinClosed", {
    group = vim.api.nvim_create_augroup("helpdesk_close", { clear = true }),
    callback = function(args)
      local closed = tonumber(args.match)
      if closed == state.header_win or closed == state.toc_win or closed == state.content_win then
        vim.schedule(M.close)
      end
    end,
  })
end

function M.setup()
  vim.api.nvim_create_user_command("Help", function()
    M.open()
  end, {})

  vim.cmd("cnoreabbrev <expr> help (getcmdtype() == ':' && getcmdline() ==# 'help') ? 'Help' : 'help'")
end

return M
