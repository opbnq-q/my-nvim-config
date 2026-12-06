return {
  {
    "lervag/vimtex",
    lazy = false,
    init = function()
      if vim.fn.isdirectory("/Library/TeX/texbin") == 1 and not vim.env.PATH:find("/Library/TeX/texbin", 1, true) then
        vim.env.PATH = "/Library/TeX/texbin:" .. vim.env.PATH
      end
      vim.g.vimtex_view_enabled = 0
      vim.g.vimtex_compiler_tectonic = {
        options = {},
      }
      vim.g.vimtex_compiler_latexmk = {
        aux_dir = vim.fn.stdpath("cache") .. "/latexmk_aux",
        options = {
          "-verbose",
          "-file-line-error",
          "-interaction=nonstopmode",
        },
      }
      vim.g.vimtex_compiler_method = function(target)
        local has_tectonic = vim.fn.executable("tectonic") == 1
        local has_latexmk = vim.fn.executable("latexmk") == 1
        if target and target ~= "[nofile]" and vim.fn.filereadable(target) == 1 and has_tectonic then
          local lines = vim.fn.readfile(target, "", 50)
          for _, line in ipairs(lines) do
            if line:find("fontspec", 1, true) or line:find("\\setmainfont", 1, true) then
              return "tectonic"
            end
          end
        end
        if has_latexmk then
          return "latexmk"
        end
        if has_tectonic then
          return "tectonic"
        end
        return "latexmk"
      end
      vim.g.vimtex_quickfix_mode = 0
    end,
    config = function()
      local frames = {
        vim.fn.nr2char(0x280b),
        vim.fn.nr2char(0x2819),
        vim.fn.nr2char(0x2839),
        vim.fn.nr2char(0x2838),
        vim.fn.nr2char(0x283c),
        vim.fn.nr2char(0x2834),
        vim.fn.nr2char(0x2826),
        vim.fn.nr2char(0x2827),
        vim.fn.nr2char(0x2807),
        vim.fn.nr2char(0x280f),
      }

      local preview = {
        win = nil,
        pages = {},
        idx = 1,
        pdf = nil,
        scale = 1.0,
        render_timer = nil,
        render_frame = 1,
      }

      local compile = {
        active = false,
        timer = nil,
        frame = 1,
      }

      local function get_tex_statusline()
        local build_label
        if compile.active then
          build_label = string.format(
            "%%#DiagnosticWarn#%%@v:lua._nvim_tex_preview@ [ %s Compiling... ] %%X",
            frames[compile.frame]
          )
        else
          build_label = "%#DiagnosticHint#%@v:lua._nvim_tex_preview@ [ :tb Build ] %X"
        end
        return build_label .. "%#TabLine#%@v:lua._nvim_tex_view@ [ :tv Preview ] %X %#StatusLine# %t %m %= %l:%c "
      end

      local function refresh_tex_statuslines()
        local stl = get_tex_statusline()
        for _, win in ipairs(vim.api.nvim_list_wins()) do
          if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
            local buf = vim.api.nvim_win_get_buf(win)
            local ft = vim.bo[buf].filetype
            if ft == "tex" or ft == "plaintex" then
              if vim.wo[win].statusline ~= stl then
                vim.wo[win].statusline = stl
              end
            end
          end
        end
        vim.cmd("redrawstatus")
      end

      local function stop_compile_spinner()
        compile.active = false
        if compile.timer then
          compile.timer:stop()
          compile.timer:close()
          compile.timer = nil
        end
        refresh_tex_statuslines()
      end

      local function start_compile_spinner()
        if compile.timer then
          return
        end
        compile.active = true
        compile.frame = 1
        refresh_tex_statuslines()
        compile.timer = vim.uv.new_timer()
        compile.timer:start(
          80,
          80,
          vim.schedule_wrap(function()
            if not compile.active then
              return
            end
            compile.frame = (compile.frame % #frames) + 1
            refresh_tex_statuslines()
          end)
        )
      end

      local function stop_render_spinner()
        if preview.render_timer then
          preview.render_timer:stop()
          preview.render_timer:close()
          preview.render_timer = nil
        end
      end

      local function sort_pages(files)
        table.sort(files, function(a, b)
          local na = tonumber(a:match("page%-(%d+)%.png$")) or 0
          local nb = tonumber(b:match("page%-(%d+)%.png$")) or 0
          return na < nb
        end)
        return files
      end

      local function close_preview_win()
        stop_render_spinner()
        if preview.win and vim.api.nvim_win_is_valid(preview.win) then
          local buf = vim.api.nvim_win_get_buf(preview.win)
          vim.api.nvim_win_close(preview.win, true)
          if vim.api.nvim_buf_is_valid(buf) and (vim.bo[buf].filetype == "image_nvim" or vim.bo[buf].buftype == "nofile") then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
          end
        end
        preview.win = nil
      end

      local function update_preview_statusline()
        if preview.win and vim.api.nvim_win_is_valid(preview.win) then
          vim.wo[preview.win].statusline = string.format(
            "%%#DiagnosticHint# PDF %d/%d  %d%%%% %%#StatusLine# [ n/p: Page | +/-: Size | q: Close ] ",
            preview.idx,
            #preview.pages,
            math.floor(preview.scale * 100 + 0.5)
          )
        end
      end

      local function apply_image_scale(buf)
        local ok, image_api = pcall(require, "image")
        if not ok then
          return
        end
        for _, img in ipairs(image_api.get_images({ buffer = buf })) do
          img.global_state.options.scale_factor = preview.scale
          img.global_state.options.max_height_window_percentage = math.floor(95 * preview.scale)
          img.global_state.options.max_width_window_percentage = math.floor(100 * preview.scale)
          img:clear()
          img:render()
        end
      end

      local function resize_preview(delta_scale)
        if not preview.win or not vim.api.nvim_win_is_valid(preview.win) then
          return
        end
        preview.scale = math.max(0.3, math.min(2.0, preview.scale + delta_scale))
        local buf = vim.api.nvim_win_get_buf(preview.win)
        apply_image_scale(buf)
        update_preview_statusline()
      end

      local function show_loading_buffer(pdf_path, target_win)
        stop_render_spinner()
        if target_win and vim.api.nvim_win_is_valid(target_win) then
          preview.win = target_win
          vim.api.nvim_set_current_win(preview.win)
        elseif not preview.win or not vim.api.nvim_win_is_valid(preview.win) then
          vim.cmd("botright vsplit")
          preview.win = vim.api.nvim_get_current_win()
          vim.wo[preview.win].winfixwidth = true
          vim.api.nvim_win_set_width(preview.win, math.max(40, math.floor(vim.o.columns * 0.5)))
        else
          vim.api.nvim_set_current_win(preview.win)
        end

        local lbuf = vim.api.nvim_create_buf(false, true)
        vim.bo[lbuf].buftype = "nofile"
        vim.bo[lbuf].bufhidden = "wipe"
        vim.bo[lbuf].swapfile = false
        vim.bo[lbuf].modifiable = true
        local fname = vim.fn.fnamemodify(pdf_path, ":t")
        preview.render_frame = 1
        vim.api.nvim_buf_set_lines(lbuf, 0, -1, false, {
          "",
          "  " .. frames[1] .. " Rendering PDF: " .. fname .. "...",
        })
        vim.bo[lbuf].modifiable = false
        vim.api.nvim_win_set_buf(preview.win, lbuf)
        vim.wo[preview.win].number = false
        vim.wo[preview.win].relativenumber = false
        vim.wo[preview.win].signcolumn = "no"
        vim.wo[preview.win].statusline = "%#DiagnosticWarn# PDF Rendering... %#StatusLine# [ q: Cancel ] "
        vim.keymap.set("n", "q", close_preview_win, { buffer = lbuf, silent = true, desc = "Close PDF preview" })

        preview.render_timer = vim.uv.new_timer()
        preview.render_timer:start(
          80,
          80,
          vim.schedule_wrap(function()
            if not vim.api.nvim_buf_is_valid(lbuf) then
              stop_render_spinner()
              return
            end
            preview.render_frame = (preview.render_frame % #frames) + 1
            vim.bo[lbuf].modifiable = true
            vim.api.nvim_buf_set_lines(lbuf, 0, -1, false, {
              "",
              "  " .. frames[preview.render_frame] .. " Rendering PDF: " .. fname .. "...",
            })
            vim.bo[lbuf].modifiable = false
          end)
        )
        return lbuf
      end

      local function show_preview_page(idx, return_win, target_win)
        stop_render_spinner()
        if #preview.pages == 0 then
          return
        end
        if idx < 1 then
          idx = 1
        elseif idx > #preview.pages then
          idx = #preview.pages
        end
        preview.idx = idx

        local cur_win = return_win or vim.api.nvim_get_current_win()
        if target_win and vim.api.nvim_win_is_valid(target_win) then
          preview.win = target_win
          vim.api.nvim_set_current_win(preview.win)
        elseif not preview.win or not vim.api.nvim_win_is_valid(preview.win) then
          vim.cmd("botright vsplit")
          preview.win = vim.api.nvim_get_current_win()
          vim.wo[preview.win].winfixwidth = true
          vim.api.nvim_win_set_width(preview.win, math.max(40, math.floor(vim.o.columns * 0.5)))
        else
          vim.api.nvim_set_current_win(preview.win)
        end

        local old_buf = vim.api.nvim_win_get_buf(preview.win)
        vim.cmd("silent edit " .. vim.fn.fnameescape(preview.pages[idx]))
        local new_buf = vim.api.nvim_win_get_buf(preview.win)
        if old_buf ~= new_buf and vim.api.nvim_buf_is_valid(old_buf) and (vim.bo[old_buf].filetype == "image_nvim" or vim.bo[old_buf].buftype == "nofile") then
          pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
        end

        apply_image_scale(new_buf)
        update_preview_statusline()

        local function set_nav(lhs, fn, desc)
          vim.keymap.set("n", lhs, fn, { buffer = new_buf, silent = true, desc = desc })
        end
        set_nav("n", function()
          show_preview_page(preview.idx + 1, vim.api.nvim_get_current_win())
        end, "Next PDF page")
        set_nav("<Right>", function()
          show_preview_page(preview.idx + 1, vim.api.nvim_get_current_win())
        end, "Next PDF page")
        set_nav("]p", function()
          show_preview_page(preview.idx + 1, vim.api.nvim_get_current_win())
        end, "Next PDF page")
        set_nav("p", function()
          show_preview_page(preview.idx - 1, vim.api.nvim_get_current_win())
        end, "Previous PDF page")
        set_nav("<Left>", function()
          show_preview_page(preview.idx - 1, vim.api.nvim_get_current_win())
        end, "Previous PDF page")
        set_nav("[p", function()
          show_preview_page(preview.idx - 1, vim.api.nvim_get_current_win())
        end, "Previous PDF page")
        set_nav("+", function()
          resize_preview(0.15)
        end, "Increase PDF preview size")
        set_nav("=", function()
          resize_preview(0.15)
        end, "Increase PDF preview size")
        set_nav("_", function()
          resize_preview(-0.15)
        end, "Decrease PDF preview size")
        set_nav("-", function()
          resize_preview(-0.15)
        end, "Decrease PDF preview size")
        set_nav("q", close_preview_win, "Close PDF preview")

        if vim.api.nvim_win_is_valid(cur_win) and cur_win ~= preview.win then
          vim.api.nvim_set_current_win(cur_win)
        end
      end

      local function open_pdf_preview(pdf_path, return_win, target_win, pdf_buf)
        if not pdf_path or pdf_path == "" or vim.fn.filereadable(pdf_path) ~= 1 then
          vim.notify("PDF file not found (build first with :tb)", vim.log.levels.WARN)
          return
        end
        if vim.fn.executable("pdftoppm") ~= 1 then
          vim.notify("pdftoppm (poppler) is required for terminal PDF preview", vim.log.levels.ERROR)
          return
        end

        local lbuf = show_loading_buffer(pdf_path, target_win)
        if pdf_buf and vim.api.nvim_buf_is_valid(pdf_buf) then
          pcall(vim.api.nvim_buf_delete, pdf_buf, { force = true })
        end
        if return_win and vim.api.nvim_win_is_valid(return_win) and return_win ~= preview.win then
          vim.api.nvim_set_current_win(return_win)
        end

        local cache_dir = vim.fn.stdpath("cache") .. "/tex_preview/" .. vim.fn.sha256(pdf_path):sub(1, 12)
        vim.fn.mkdir(cache_dir, "p")
        for _, old in ipairs(vim.fn.glob(cache_dir .. "/page-*.png", false, true)) do
          vim.fn.delete(old)
        end

        local out_prefix = cache_dir .. "/page"
        vim.system({ "pdftoppm", "-png", "-r", "200", pdf_path, out_prefix }, { text = true }, function(res)
          vim.schedule(function()
            stop_render_spinner()
            if res.code ~= 0 then
              if vim.api.nvim_buf_is_valid(lbuf) then
                pcall(vim.api.nvim_buf_delete, lbuf, { force = true })
              end
              vim.notify("PDF render failed: " .. (res.stderr or ""), vim.log.levels.ERROR)
              return
            end
            local pages = sort_pages(vim.fn.glob(cache_dir .. "/page-*.png", false, true))
            if #pages == 0 then
              if vim.api.nvim_buf_is_valid(lbuf) then
                pcall(vim.api.nvim_buf_delete, lbuf, { force = true })
              end
              vim.notify("No PDF pages rendered", vim.log.levels.WARN)
              return
            end
            preview.pages = pages
            preview.pdf = pdf_path
            local target_idx = target_win and 1 or math.min(preview.idx, #pages)
            show_preview_page(target_idx, return_win, preview.win)
          end)
        end)
      end

      local function get_current_pdf()
        local ok, pdf = pcall(vim.api.nvim_eval, "b:vimtex.compiler.get_file('pdf')")
        if ok and type(pdf) == "string" and pdf ~= "" then
          return pdf
        end
        local name = vim.api.nvim_buf_get_name(0)
        if name ~= "" then
          return name:gsub("%.tex$", ".pdf")
        end
        return ""
      end

      local function tex_preview_only()
        if preview.win and vim.api.nvim_win_is_valid(preview.win) then
          close_preview_win()
          return
        end
        open_pdf_preview(get_current_pdf(), vim.api.nvim_get_current_win())
      end

      local function tex_build_only()
        local buf = vim.api.nvim_get_current_buf()
        local ft = vim.bo[buf].filetype
        if ft ~= "tex" and ft ~= "plaintex" then
          vim.notify("Open a TeX/LaTeX file first", vim.log.levels.WARN)
          return
        end
        if vim.api.nvim_eval("exists('b:vimtex')") ~= 1 then
          vim.notify("VimTeX is not attached to this buffer", vim.log.levels.WARN)
          return
        end
        local group = vim.api.nvim_create_augroup("vimtex_tb_build_" .. buf, { clear = true })
        vim.api.nvim_create_autocmd("User", {
          group = group,
          pattern = "VimtexEventCompileSuccess",
          once = true,
          callback = function()
            pcall(vim.api.nvim_del_augroup_by_id, group)
            vim.schedule(function()
              vim.notify("TeX PDF built", vim.log.levels.INFO)
            end)
          end,
        })
        vim.api.nvim_create_autocmd("User", {
          group = group,
          pattern = "VimtexEventCompileFailed",
          once = true,
          callback = function()
            pcall(vim.api.nvim_del_augroup_by_id, group)
            vim.schedule(function()
              vim.notify("TeX compile failed (see :VimtexErrors)", vim.log.levels.ERROR)
              pcall(vim.cmd, "VimtexErrors")
            end)
          end,
        })
        vim.cmd("VimtexCompile")
      end

      _G._nvim_tex_preview = tex_build_only
      _G._nvim_tex_view = tex_preview_only
      vim.api.nvim_create_user_command("Tb", tex_build_only, { desc = "Compile TeX to PDF" })
      vim.api.nvim_create_user_command("Tv", tex_preview_only, { desc = "Toggle PDF preview in terminal" })
      vim.cmd("cnoreabbrev <expr> tb (getcmdtype() == ':' && getcmdline() ==# 'tb') ? 'Tb' : 'tb'")
      vim.cmd("cnoreabbrev <expr> tv (getcmdtype() == ':' && getcmdline() ==# 'tv') ? 'Tv' : 'tv'")

      local group = vim.api.nvim_create_augroup("vimtex_hint_statusline", { clear = true })
      vim.api.nvim_create_autocmd("BufReadCmd", {
        group = group,
        pattern = "*.pdf",
        callback = function(args)
          local pdf_buf = args.buf
          local pdf_path = vim.api.nvim_buf_get_name(pdf_buf)
          if pdf_path == "" or vim.fn.filereadable(pdf_path) ~= 1 then
            return
          end
          local win = vim.fn.win_findbuf(pdf_buf)[1] or vim.api.nvim_get_current_win()
          vim.schedule(function()
            open_pdf_preview(pdf_path, win, win, pdf_buf)
          end)
        end,
      })

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "VimtexEventCompileStarted",
        callback = function()
          start_compile_spinner()
        end,
      })

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "VimtexEventCompileSuccess",
        callback = function()
          stop_compile_spinner()
          if preview.win and vim.api.nvim_win_is_valid(preview.win) then
            local pdf = get_current_pdf()
            if pdf ~= "" and vim.fn.filereadable(pdf) == 1 then
              open_pdf_preview(pdf, vim.api.nvim_get_current_win())
            end
          end
        end,
      })

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = { "VimtexEventCompileFailed", "VimtexEventCompileStopped" },
        callback = function()
          stop_compile_spinner()
        end,
      })

      vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter", "WinEnter" }, {
        group = group,
        callback = function(args)
          local buf = args.buf
          if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
            return
          end
          local ft = vim.bo[buf].filetype
          if ft ~= "tex" and ft ~= "plaintex" then
            return
          end
          vim.keymap.set("n", "<localleader>lv", tex_preview_only, {
            buffer = buf,
            silent = true,
            desc = "Toggle PDF preview in terminal",
          })
          local stl = get_tex_statusline()
          for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_config(win).relative == "" then
              if vim.wo[win].statusline ~= stl then
                vim.wo[win].statusline = stl
              end
            end
          end
        end,
      })
    end,
  },
}
