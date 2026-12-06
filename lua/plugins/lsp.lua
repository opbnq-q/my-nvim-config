return {
  {
    "williamboman/mason.nvim",
    opts = {},
  },
  {
    "williamboman/mason-lspconfig.nvim",
    dependencies = {
      "williamboman/mason.nvim",
      "neovim/nvim-lspconfig",
      "saghen/blink.cmp",
    },
    config = function()
      local capabilities = require("blink.cmp").get_lsp_capabilities()

      vim.lsp.config("*", {
        capabilities = capabilities,
      })

      local vue_language_server_path = vim.fn.stdpath("data")
        .. "/mason/packages/vue-language-server/node_modules/@vue/language-server"

      local vue_plugin = {
        name = "@vue/typescript-plugin",
        location = vue_language_server_path,
        languages = { "vue" },
        configNamespace = "typescript",
      }

      vim.lsp.config("vtsls", {
        settings = {
          vtsls = {
            tsserver = {
              globalPlugins = {
                vue_plugin,
              },
            },
          },
        },
        filetypes = { "typescript", "javascript", "javascriptreact", "typescriptreact", "vue" },
      })

      vim.lsp.config("vue_ls", {
        filetypes = { "vue" },
        root_markers = {
          "nuxt.config.ts",
          "nuxt.config.js",
          "nuxt.config.mjs",
          "vite.config.ts",
          "package.json",
          ".git",
        },
      })

      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            diagnostics = {
              globals = { "vim" },
            },
          },
        },
      })

      require("mason-lspconfig").setup({
        automatic_enable = {
          exclude = { "ts_ls" },
        },
        ensure_installed = {
          "pyright",
          "vtsls",
          "vue_ls",
          "html",
          "cssls",
          "tailwindcss",
          "jsonls",
          "lua_ls",
          "clangd",
          "neocmake",
          "texlab",
        },
      })
    end,
  },
}
