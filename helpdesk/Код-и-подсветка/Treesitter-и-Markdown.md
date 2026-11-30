# Код и подсветка / Treesitter и Markdown

## Treesitter (`nvim-treesitter`, ветка `main`)

Подсветка синтаксиса автоматически включается на событии `FileType` через `vim.treesitter.start`.

Настроенные парсеры:
`lua`, `vim`, `vimdoc`, `python`, `javascript`, `typescript`, `html`, `css`, `markdown`, `markdown_inline`.

### Полезные команды

| Команда | Назначение |
| --- | --- |
| `:TSUpdate` | Обновить установленные парсеры |
| `:TSInstall <язык>` | Установить парсер для нового языка |
| `:checkhealth nvim-treesitter` | Проверить состояние парсеров и query-файлов |

## Markdown и изображения

- **`render-markdown.nvim`** — красивое отображение заголовков, списков, блоков кода и таблиц (`pipe_table.style = "full"`) прямо в буфере. В режиме редактирования строки под курсором отображаются в исходном виде.
- **`image.nvim`** — рендеринг изображений в Markdown-файлах (`backend = "kitty"`, `processor = "magick_cli"` через системный `magick`). Для работы отображения картинок Neovim должен запускаться в терминале с поддержкой Kitty Graphics Protocol (например, Kitty или совместимый терминал).
