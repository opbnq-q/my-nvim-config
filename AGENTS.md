# Конфигурация nvim

Конфигурация Neovim (`>= 0.12`, текущая версия `v0.12.6`) на Lua с менеджером плагинов `lazy.nvim`.

Базовые принципы:
- `<leader>` и `<localleader>` — пробел (`" "`).
- Во всех `.lua`-файлах используется только английский язык (ASCII) и полностью отсутствуют комментарии.
- Вся русскоязычная пользовательская документация, клавиши и ответы на частые вопросы хранятся в папке `helpdesk/`.
- Не хранить в репозитории резервные копии (`*.bak`, `*_copy` и т.п.).

## Существующие плагины и их настройки

- **`folke/tokyonight.nvim`** (`lua/plugins/colorscheme.lua`):
  - Тема `tokyonight-night`, `lazy = false`, `priority = 1000`.
  - Прозрачный фон (`transparent = true`, `styles.sidebars = "transparent"`, `styles.floats = "transparent"`).
  - `on_highlights`: `DiagnosticUnnecessary` привязана к `Normal`; `NeoTreeFloatBorder`, `NeoTreeFloatTitle`, `NeoTreeTitleBar` используют `c.blue`, прозрачный фон и `bold = true`.
- **Независимые вкладки сплитов** (`lua/config/wintabs.lua`) + **`nvim-tree/nvim-web-devicons`** (`lua/plugins/ui.lua`):
  - В каждом редакторском окне (включая `:vsp` / `:sp`) своя строка вкладок в `winbar`, глобальный `showtabline = 0`.
  - Новый сплит (`:vsp` / `:sp`) открывает только текущий (или переданный) файл, а дальнейшие открытия, переключения (`<S-h>`, `<S-l>`, `<Tab>`, `<S-Tab>`, клик) и закрытия (`×`, `<leader>bd`) происходят независимо внутри окна.
  - Пустые неизменённые безымянные буферы (`[No Name]`) скрываются, совпадающие имена файлов дополняются минимальным общим путём (`dir/CMakeLists.txt`).
- **`nvim-neo-tree/neo-tree.nvim`** (`lua/plugins/ui.lua`, ветка `v3.x`):
  - `lazy = false`, зависимости: `plenary.nvim`, `nvim-web-devicons`, `nui.nvim`.
  - Хоткеи: `<leader>e` (`Neotree toggle`), `<leader>bl` (`Neotree toggle buffers right`).
  - `close_if_last_window = false` (чтобы закрытие floating-окон вроде `Search:` не завершало Neovim), `popup_border_style = "rounded"`, `window.width = 30`.
  - `filesystem.hijack_netrw_behavior = "open_default"`, `follow_current_file.enabled = true`, `use_libuv_file_watcher = true`, `filtered_items` показывает все скрытые файлы, папки и `.gitignore`-элементы; в `lua/config/autocmds.lua` убирается пустая/служебная `statusline` у `neo-tree` и `nofile`-окон.
  - Кастомные бинды в `filesystem.window.mappings`:
    - `%` → `add` (`show_path = "relative"`, поддерживает `path/filename.ext`)
    - `d` → `add_directory` (`show_path = "relative"`)
    - `D` → `delete`
    - `R` → `rename`
- **`nvim-treesitter/nvim-treesitter`** (`lua/plugins/treesitter.lua`, ветка `main`):
  - `lazy = false`, `build = ":TSUpdate"`.
  - Парсеры: `c`, `cpp`, `lua`, `vim`, `vimdoc`, `python`, `javascript`, `typescript`, `tsx`, `vue`, `html`, `css`, `scss`, `json`, `markdown`, `markdown_inline`, `cmake`, `latex`, `bibtex`.
  - Подсветка и сворачивание блоков кода (Treesitter `vim.treesitter.foldexpr`, затем LSP `vim.lsp.foldexpr`, затем `indent` + кликабельная `foldcolumn = "1"`) запускаются через автокоманды в `lua/config/autocmds.lua`.
- **`williamboman/mason.nvim`, `williamboman/mason-lspconfig.nvim`, `neovim/nvim-lspconfig`** (`lua/plugins/lsp.lua`):
  - Настройка LSP через нативный API Neovim (`vim.lsp.config`) с пробросом `require("blink.cmp").get_lsp_capabilities()` в `vim.lsp.config("*", ...)`.
  - Для `lua_ls` объявлен глобал `vim`; `vtsls` настроен с `@vue/typescript-plugin` и `vue_ls` (гибридный режим для Vue 3 и Nuxt), `automatic_enable.exclude = { "ts_ls" }`.
  - `ensure_installed`: `pyright`, `vtsls`, `vue_ls`, `html`, `cssls`, `tailwindcss`, `jsonls`, `lua_ls`, `clangd`, `neocmake`, `texlab`.
- **`saghen/blink.cmp`** (`lua/plugins/completion.lua`):
  - `version = "*"`, `keymap.preset = "super-tab"`, `appearance.use_nvim_cmp_as_default = true`, `nerd_font_variant = "mono"`.
  - Источники: `lsp`, `path`, `snippets`, `buffer`.
- **`MeanderingProgrammer/render-markdown.nvim`** (`lua/plugins/markdown.lua`):
  - Зависимости: `nvim-treesitter`, `nvim-web-devicons`.
  - `pipe_table.style = "full"`.
- **`3rd/image.nvim`** (`lua/plugins/markdown.lua`):
  - `build = false`, `backend = "kitty"`, `processor = "magick_cli"`, интеграция с `markdown` (`only_render_image_at_cursor = false`).
- **Встроенный просмотрщик справки** (`lua/config/helpdesk.lua`):
  - Пользовательская команда `:Help` и сокращение командной строки `:help` (при пустых аргументах).
  - Открывает 3-оконный readonly floating-интерфейс: шапка с кликабельными кнопками (`[ x Close ]`, `[ / Search ]`, `[ Contents ]`), оглавление слева по структуре `helpdesk/` и отрендеренная через `render-markdown.nvim` глава справа (с отключённым `anti_conceal` и `concealcursor = "nvic"`, чтобы рендер не сбрасывался на строке с курсором).
  - Поддерживает поиск `/` по всем `.md`-файлам `helpdesk/` с переходом по `Enter` на нужную строку.
- **Менеджер терминалов** (`lua/config/terminal.lua`):
  - `` <C-`> `` (в режимах `n`, `t`, `i`) скрывает/показывает нижнюю панель с вкладками терминалов без завершения процессов.
  - Вкладки терминалов в `winbar` и кликабельные кнопки в `statusline` (`[ + New: <Space>tn ]`, `[ x Kill: <Space>tx ]`, `[ < Prev: <Space>th ]`, `[ > Next: <Space>tl ]`, `` [ _ Hide: <C-`> ] ``).
  - Закрытие по `<leader>tx` / `[ x Kill ]` завершает процесс через `jobstop` и удаляет буфер терминала.
  - `<S-Left>`, `<S-Down>`, `<S-Up>`, `<S-Right>` в `lua/config/keymaps.lua` работают в режимах `n` и `t` для фокуса между окнами.
- **Автообновление и установка** (`lua/config/updater.lua`, `install.sh`):
  - Команда `:Update` (и сокращение `:update`) клонирует репозиторий `origin` во временную папку, заменяет `~/.config/nvim` и запускает `install.sh --reinstall` во всплывающем окне терминала.
  - `install.sh` поддерживает macOS, Linux (`apt`, `pacman`, `dnf`, `zypper`, `apk`, `xbps` + бинарный релиз Neovim `>= 0.12`), FreeBSD и Windows shell, имеет анимацию, прогресс-бар и интерактивное меню удаления старых файлов (`[1]` удалить всё, `[2]` оставить данные, `[3]` остановить установку).

## Файловая структура

```text
~/.config/nvim/
├── init.lua                    # Точка входа: options -> keymaps -> autocmds -> lazy -> helpdesk -> terminal -> wintabs -> search_menu -> updater
├── install.sh                  # Кроссплатформенный цветной установщик с анимациями и очисткой
├── lazy-lock.json              # Зафиксированные ревизии плагинов
├── AGENTS.md                   # Инструкция и регламент работы для агентов
├── README.md                   # Документация репозитория и инструкция по установке
├── helpdesk/                   # Пользовательская документация на русском языке
│   ├── README.md               # Оглавление helpdesk
│   ├── Основные-клавиши/       # Базовые бинды, окна, буферы и вкладки
│   ├── Дерево-файлов/          # Управление neo-tree, файлами и фильтрами
│   ├── Поиск/                  # Единое всплывающее меню поиска/замены, neo-tree и Helpdesk
│   ├── Терминал/               # Управление группой вкладок терминалов
│   ├── Код-и-подсветка/        # LSP, blink.cmp, Treesitter, Markdown/image
│   └── Частые-вопросы/         # FAQ по типичным сценариям и проблемам
└── lua/
    ├── config/
    │   ├── options.lua         # mapleader, отключение netrw, опции vim.opt
    │   ├── keymaps.lua         # Глобальные хоткеи, якоря прокрутки, ZZ/SS/gq и <leader>bd
    │   ├── autocmds.lua        # Treesitter start/folding, highlight_yank, очистка пустого [No Name]
    │   ├── lazy.lua            # Bootstrap lazy.nvim и импорт lua/plugins
    │   ├── helpdesk.lua        # Интерактивный readonly-просмотрщик книги helpdesk
    │   ├── terminal.lua        # Группа вкладок терминалов с кликабельными кнопками
    │   ├── wintabs.lua         # Независимая панель вкладок (winbar) для каждого сплита редактора
    │   ├── search_menu.lua     # Единое всплывающее меню поиска/замены, LSP Rename и GoTo
    │   └── updater.lua         # Команда :Update / :update (переустановка из Git)
    └── plugins/
        ├── colorscheme.lua     # tokyonight.nvim
        ├── ui.lua              # nvim-web-devicons, neo-tree.nvim
        ├── treesitter.lua      # nvim-treesitter
        ├── lsp.lua             # mason, mason-lspconfig, nvim-lspconfig
        ├── completion.lua      # blink.cmp
        ├── markdown.lua        # render-markdown.nvim, image.nvim
        └── tex.lua             # vimtex (LaTeX/TeX)
```

## Схема добавления плагинов

1. **Выбор файла**:
   - Внешний вид/тема → `lua/plugins/colorscheme.lua`.
   - Интерфейсные панели, таблайны, проводник → `lua/plugins/ui.lua`.
   - Поиск, навигация, редактирование → `lua/plugins/editor.lua`.
   - Парсеры/синтаксис → `lua/plugins/treesitter.lua`.
   - LSP, форматтеры, линтеры → `lua/plugins/lsp.lua`.
   - Автодополнение и сниппеты → `lua/plugins/completion.lua`.
   - Работа с Markdown/документами → `lua/plugins/markdown.lua`.
   - Новая самостоятельная категория (например, Git или отладка) → отдельный файл `lua/plugins/<category>.lua`, возвращающий таблицу спецификаций `lazy.nvim` (`lazy.lua` подхватит его автоматически через `{ import = "plugins" }`).
2. **Формат спецификации**:
   - Использовать стандартный формат `lazy.nvim`: `{ "owner/repo", ... }`.
   - Предпочитать `opts = { ... }` вместо лишнего `config = function() ... end`, если не нужна дополнительная логика инициализации.
   - Все `keys` снабжать кратким английским `desc`.
   - Указывать явные `dependencies`, если важен порядок загрузки (как у `mason.nvim` перед `mason-lspconfig.nvim`).
   - Не использовать комментарии и не-ASCII символы внутри `.lua`-файлов.
3. **Совместимость**:
   - Для LSP использовать `vim.lsp.config` / `vim.lsp.enable` (без устаревшего `require("lspconfig").<server>.setup`).
   - Для `nvim-treesitter` (`main`) добавлять новые парсеры в `install({...})` и не полагаться на старый модуль `nvim-treesitter.configs`.
   - Проверять отсутствие префиксных конфликтов с уже занятыми комбинациями `<leader>` (`<leader>e`, `<leader>d`, `<leader>q`, `<leader>bd`, `<leader>bl`, `<leader>tn`, `<leader>tx`, `<leader>th`, `<leader>tl`).

## Алгоритм изменения конфигурации

При любом изменении конфигурации выполнять шаги строго по порядку:

1. **Анализ и чтение затронутых модулей**:
   - Прочитать соответствующие файлы в `lua/config/` и `lua/plugins/` (а при необходимости — документацию установленного плагина в `~/.local/share/nvim/lazy/`).
   - Проверить отсутствие конфликтов клавиш (особенно префиксных коллизий вроде `<leader>b` и `<leader>bd`), конфликтов опций (например, `close_if_last_window` при работе с floating-окнами) и порядка инициализации (`mapleader` должен задаваться до `lazy.setup`).
2. **Внесение правок в `.lua`-файлы**:
   - Изменять минимально необходимый набор файлов, не менять суть конфигурации без запроса пользователя.
   - Соблюдать чистоту кода: без комментариев, без русского языка в `.lua`, без дублирования логики и без временных/резервных файлов.
3. **Проверка в headless Neovim**:
   - Запускать `PATH="/opt/homebrew/bin:$PATH" nvim --headless "+Lazy load all" +qa` и убеждаться, что код выхода `0` и нет ошибок в `:messages`.
   - При изменении хоткеев, LSP, Treesitter или UI-поведения — дополнительно проверять их программно в `nvim --headless` (например, `nmap <Space>`, `checkhealth nvim-treesitter`, `vim.lsp.is_enabled(...)`, симуляция сценариев через `nvim_feedkeys`).
4. **Обязательное обновление `helpdesk/`**:
   - После любых изменений клавиш, команд, опций, поведения плагинов или добавления/удаления плагинов **обязательно** обновить соответствующие `.md`-файлы в `helpdesk/` (и оглавление `helpdesk/README.md`, если добавлен новый файл или раздел).
   - Убедиться, что все описания в `helpdesk/` написаны на русском языке, актуальны, не содержат устаревших биндов и отражают все клавиши и частые вопросы по изменённой функциональности.
   - Если изменились структура, список плагинов или правила работы с конфигом — синхронизировать и `AGENTS.md`.
5. **Финальная верификация**:
   - Проверить дерево файлов `~/.config/nvim` (`git status`), отсутствие комментариев (`--`) и не-ASCII символов в `.lua`-файлах.

## Helpdesk

Папка `helpdesk/` содержит подробную русскоязычную справку для пользователя по всем возможностям текущей конфигурации, клавишам и частым вопросам.

- **Структура**: родительская папка задаёт крупный раздел (заголовок), внутри находятся тематические `.md`-файлы (оглавление в `helpdesk/README.md`).
- **Разделы**:
  - `Основные-клавиши/` — общие сочетания, окна, буферы и вкладки.
  - `Дерево-файлов/` — `neo-tree`: навигация, операции с файлами (`%`, `d`, `D`, `R`), поиск и фильтры.
  - `Поиск/` — единое всплывающее меню поиска/замены (`/`), умное LSP-переименование (`Shift + /`), переходы (`gd`), `neo-tree` и `Helpdesk`.
  - `Терминал/` — управление группой вкладок терминалов (`` Ctrl + ` ``, кнопки и завершение процессов).
  - `Код-и-подсветка/` — LSP (`mason`), автодополнение (`blink.cmp`), Treesitter, Markdown и изображения.
  - `Частые-вопросы/` — практический FAQ по частым сценариям и решению типовых вопросов.
- **Требования к поддержке**: любое изменение конфигурации должно сопровождаться актуализацией `helpdesk/` в рамках шага 4 алгоритма выше.
