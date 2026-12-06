local function set_win_fold(win, enable, col, method, expr)
  if vim.wo[win].foldenable ~= enable then
    vim.wo[win].foldenable = enable
  end
  if vim.wo[win].foldcolumn ~= col then
    vim.wo[win].foldcolumn = col
  end
  if method and vim.wo[win].foldmethod ~= method then
    vim.wo[win].foldmethod = method
  end
  if expr and vim.wo[win].foldexpr ~= expr then
    vim.wo[win].foldexpr = expr
  end
end

local function apply_win_folding(win, buf)
  if not vim.api.nvim_win_is_valid(win) or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local bt = vim.bo[buf].buftype
  local ft = vim.bo[buf].filetype
  if bt ~= "" or ft == "image_nvim" or ft == "neo-tree" or ft == "helpdesk" then
    set_win_fold(win, false, "0", nil, nil)
    if bt ~= "terminal" and vim.api.nvim_win_get_config(win).relative == "" then
      if vim.wo[win].statusline ~= "%#Normal#%=" then
        vim.wo[win].statusline = "%#Normal#%="
      end
    end
    return
  end

  if vim.api.nvim_win_get_config(win).relative == "" then
    local stl = vim.wo[win].statusline
    if stl == "%#Normal#%=" or (ft ~= "tex" and ft ~= "plaintex" and stl:find("_nvim_tex_preview", 1, true)) then
      vim.wo[win].statusline = ""
    end
  end

  if vim.api.nvim_buf_line_count(buf) > 2500 then
    set_win_fold(win, true, "1", "indent", nil)
    return
  end

  local lang = vim.treesitter.language.get_lang(ft) or ft
  local has_ts = false
  if lang and lang ~= "" and pcall(vim.treesitter.get_parser, buf, lang) then
    has_ts = vim.treesitter.query.get(lang, "folds") ~= nil
  end

  if has_ts then
    set_win_fold(win, true, "1", "expr", "v:lua.vim.treesitter.foldexpr()")
    return
  end

  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
    if client:supports_method("textDocument/foldingRange", buf) then
      set_win_fold(win, true, "1", "expr", "v:lua.vim.lsp.foldexpr()")
      return
    end
  end

  set_win_fold(win, true, "1", "indent", nil)
end

local ts_group = vim.api.nvim_create_augroup("treesitter_start", { clear = true })

vim.api.nvim_create_autocmd("FileType", {
  group = ts_group,
  callback = function(args)
    local ft = vim.bo[args.buf].filetype
    if vim.bo[args.buf].buftype == "" and ft ~= "tex" and ft ~= "plaintex" then
      pcall(vim.treesitter.start, args.buf)
    end
    for _, win in ipairs(vim.fn.win_findbuf(args.buf)) do
      apply_win_folding(win, args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter" }, {
  group = ts_group,
  callback = function(args)
    local cur = vim.api.nvim_get_current_win()
    if vim.api.nvim_win_is_valid(cur) and vim.api.nvim_win_get_buf(cur) == args.buf then
      apply_win_folding(cur, args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("lsp_folding", { clear = true }),
  callback = function(args)
    for _, win in ipairs(vim.fn.win_findbuf(args.buf)) do
      apply_win_folding(win, args.buf)
    end
  end,
})

vim.api.nvim_create_autocmd("TextYankPost", {
  group = vim.api.nvim_create_augroup("highlight_yank", { clear = true }),
  callback = function()
    vim.hl.on_yank()
  end,
})

vim.api.nvim_create_autocmd("BufEnter", {
  group = vim.api.nvim_create_augroup("cleanup_empty_unnamed_buffer", { clear = true }),
  callback = function(args)
    if not vim.api.nvim_buf_is_valid(args.buf) then
      return
    end
    if vim.bo[args.buf].buftype ~= "" or vim.api.nvim_buf_get_name(args.buf) == "" then
      return
    end
    local entered = args.buf
    vim.schedule(function()
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if buf ~= entered and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
          local name = vim.api.nvim_buf_get_name(buf)
          if
            name == ""
            and vim.bo[buf].buftype == ""
            and not vim.bo[buf].modified
            and #vim.fn.win_findbuf(buf) == 0
          then
            local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            if #lines <= 1 and (lines[1] or "") == "" then
              pcall(vim.api.nvim_buf_delete, buf, { force = false })
            end
          end
        end
      end
    end)
  end,
})
