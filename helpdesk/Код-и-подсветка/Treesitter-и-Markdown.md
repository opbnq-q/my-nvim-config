# Код и подсветка / Treesitter и Markdown

## Treesitter (`nvim-treesitter`, ветка `main`)

Подсветка синтаксиса автоматически включается на событии `FileType` через `vim.treesitter.start`.

Настроенные парсеры:
`lua`, `vim`, `vimdoc`, `python`, `javascript`, `typescript`, `html`, `css`, `markdown`, `markdown_inline`, `cmake`.

### Полезные команды

| Команда | Назначение |
| --- | --- |
| `:TSUpdate` | Обновить установленные парсеры |
| `:TSInstall <язык>` | Установить парсер для нового языка |
| `:checkhealth nvim-treesitter` | Проверить состояние парсеров и query-файлов |

## Markdown и изображения

- **`render-markdown.nvim`** — красивое отображение заголовков, списков, блоков кода и таблиц (`pipe_table.style = "full"`) прямо в буфере. При редактировании обычных `.md`-файлов строка под курсором отображается в исходном виде, а в окне справки `Helpdesk` (`:help`) `anti_conceal` отключён, чтобы текст всегда оставался ровно отрендеренным при перемещении курсора.
- **`image.nvim`** — рендеринг изображений в Markdown-файлах (`backend = "kitty"`, `processor = "magick_cli"` через системный `magick`). Для работы отображения картинок Neovim должен запускаться в терминале с поддержкой Kitty Graphics Protocol (например, Kitty или совместимый терминал).
