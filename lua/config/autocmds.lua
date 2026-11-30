vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("treesitter_start", { clear = true }),
  callback = function(args)
    pcall(vim.treesitter.start, args.buf)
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
