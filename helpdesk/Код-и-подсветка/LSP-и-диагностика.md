# Код и подсветка / LSP и диагностика

Управление языковыми серверами настроено через `mason.nvim`, `mason-lspconfig.nvim` и нативный `vim.lsp.config` (Neovim 0.12).

## Настроенные LSP-серверы

- `vtsls` — TypeScript / JavaScript / TSX / JSX (подключён `@vue/typescript-plugin`, авто-включение устаревшего `ts_ls` отключено)
- `vue_ls` — Vue 3 / Nuxt SFC (`*.vue`, гибридный режим с `vtsls` для `<script setup>`, HTML и CSS шаблонов)
- `tailwindcss` — подсказки и автодополнение классов Tailwind CSS
- `jsonls` — `package.json`, `tsconfig.json`, `.nuxt/tsconfig.json`
- `html` / `cssls` — HTML / CSS
- `pyright` — Python
- `lua_ls` — Lua (с глобалом `vim`)
- `clangd` — C / C++
- `neocmake` — CMake (`CMakeLists.txt`, `*.cmake`)
- `texlab` — LaTeX / BibTeX (`*.tex`, `*.bib`)

## Поддержка Vue 3 и Nuxt

- Для проектов на **Vue 3** и **Nuxt** (`nuxt.config.ts`, `nuxt.config.js`, `nuxt.config.mjs`) работают одновременно `vue_ls` (шаблон, стили, директивы Vue) и `vtsls` с плагином `@vue/typescript-plugin` (типизация `<script setup lang="ts">`, компоненты, композаблы и автоимпорты Nuxt из `.nuxt/tsconfig.json`).
- В проекте Nuxt при первом создании проекта достаточно один раз выполнить `npx nuxi prepare` (или запустить dev-сервер `npm run dev`), чтобы сгенерировался `.nuxt/tsconfig.json` и заработали все автоимпорты (`useFetch`, `useRoute`, `#imports`).

## Клавиши LSP и диагностики

| Клавиша | Режим | Действие |
| --- | --- | --- |
| `Пробел + d` | Normal | Всплывающее окно ошибки/предупреждения на текущей строке |
| `Пробел + q` | Normal | Открыть / закрыть список всех ошибок файла внизу (`setloclist`) |
| `]d` / `[d` | Normal | Следующая / предыдущая диагностика в файле |
| `K` | Normal | Документация символа под курсором (`hover`) |
| `gra` | Normal / Visual | Исправления и code actions (`vim.lsp.buf.code_action`) |
| `gq` | Normal / Visual | Форматирование файла (Normal) или выделения (Visual) через LSP |
| `Ctrl + s` | Insert | Подсказка параметров функции (`signature_help`) |

Переходы к декларациям (`gd`, `gD`), ссылкам и умное LSP-переименование (`?`) находятся в едином меню поиска — см. [Поиск, замена и переходы](../Поиск/Поиск-по-файлам-и-справке.md).

## Команды Mason и LSP

| Команда | Назначение |
| --- | --- |
| `:Mason` | Интерфейс установки и обновления LSP-серверов |
| `:LspInstall <сервер>` | Установить LSP-сервер |
| `:LspUninstall <сервер>` | Удалить LSP-сервер |
| `:checkhealth vim.lsp` | Проверить активные LSP-клиенты и диагностику |
| `:lsp restart` | Перезапустить активные LSP-серверы |
