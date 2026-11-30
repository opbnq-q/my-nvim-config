# Код и подсветка / LSP и диагностика

Управление языковыми серверами настроено через `mason.nvim`, `mason-lspconfig.nvim` и нативный `vim.lsp.config` (Neovim 0.12).

## Установленные LSP-серверы

- `pyright` — Python
- `ts_ls` — JavaScript / TypeScript
- `html` — HTML
- `cssls` — CSS
- `lua_ls` — Lua (настроен с глобалом `vim`)
- `clangd` — C / C++
- `neocmake` — CMake (`CMakeLists.txt`, `*.cmake`)

## Клавиши LSP и диагностики

| Клавиша | Режим | Действие |
| --- | --- | --- |
| `Пробел + d` | Normal | Открыть всплывающее окно с ошибкой/предупреждением на текущей строке |
| `Пробел + q` | Normal | Открыть / закрыть список всех ошибок файла внизу (`setloclist`) |
| `]d` / `[d` | Normal | Перейти к следующей / предыдущей диагностике в файле |
| `K` | Normal | Показать документацию по символу под курсором (`hover`) |
| `Ctrl + ]` | Normal | Перейти к определению (`tagfunc` / LSP) |
| `grn` | Normal | Переименовать символ во всём проекте (`vim.lsp.buf.rename`) |
| `gra` | Normal / Visual | Показать доступные исправления и действия (`code_action`) |
| `grr` | Normal | Найти все использования символа (`references`) |
| `gri` | Normal | Перейти к реализации (`implementation`) |
| `grt` | Normal | Перейти к определению типа (`type_definition`) |
| `grx` | Normal | Запустить CodeLens (`codelens.run`) |
| `gO` | Normal | Список символов документа (`document_symbol`) |
| `gq` | Normal / Visual | Форматировать весь файл (Normal) или выделение (Visual) через LSP (`=` при отсутствии LSP) |
| `Ctrl + s` | Insert | Показать подсказку сигнатуры функции (`signature_help`) |

## Команды Mason и LSP

| Команда | Назначение |
| --- | --- |
| `:Mason` | Открыть интерфейс менеджера пакетов Mason |
| `:LspInstall <сервер>` | Установить дополнительный LSP-сервер |
| `:LspUninstall <сервер>` | Удалить LSP-сервер |
| `:checkhealth vim.lsp` | Проверить активные LSP-клиенты и их статус |
| `:lsp restart` | Перезапустить активные LSP-серверы |
