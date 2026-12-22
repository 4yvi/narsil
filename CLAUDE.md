# CLAUDE.md проекта: console (приложение Narsil)

## Цель
Нативная консоль для Mac под Claude Code, Codex и OpenCode: проекты слева, вкладки, статусы сессий и уведомления, вид как в клиенте БД. SwiftUI, терминал на SwiftTerm.

## Статус
in progress: первая версия собрана и установлена в /Applications 2026-12-22. Название Narsil (меч из «Властелина колец») выбрал владелец 2026-12-22, до этого Pult; папка проекта и модули остались `console`. План: ../../plans/console/2026-12-22-nativnaya-konsol.md

## Бюджет и сроки
Без бюджета и жёстких сроков.

## Правила
- Общие правила хаба действуют, см. ../../CLAUDE.md
- Каждую законченную порцию работы коммитить и пушить в `origin main`. Репозиторий github.com/4yvi/narsil приватный.
- Все коммиты только от владельца (`Alexey Trofimov <gadruit@gmail.com>`), без `Co-Authored-By`.
- Приложение само `~/.claude/settings.json` не меняет. Хуки и плагин ставит `scripts/install-hooks.py` (владелец согласился 2026-12-22); список событий там, в `plugins/opencode/tui.ts` и в `HookEvent` должен совпадать. Лимиты: `Usage.swift` и `UsageCommand.swift`. У владельца нет подписок Codex и OpenCode Go: их лимиты писались по схемам и не проверены.
- Значки и анимации перенесены из Vibe Notch (Apache-2.0), упоминание в THIRD_PARTY_NOTICES.md.
- Проверять с `CONSOLE_HOME=<пустая папка>`, чтобы не трогать настоящий список проектов.
