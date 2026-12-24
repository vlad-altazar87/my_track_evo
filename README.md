# My Track Evo

Кроссплатформенный трекер задач для **Windows** и **Android** с облачной
базой Supabase. Разделы-доски «Сделать / В процессе / Готово», карточки
с картинками и цветами, архив, поиск, три цветовые темы.

## Быстрый старт

1. Создайте бесплатный проект на [supabase.com](https://supabase.com).
2. Выполните `supabase/schema.sql` в SQL Editor проекта.
3. Скопируйте **Project URL** и **anon public key** (Settings → API).
4. Впишите их в `.vscode/launch.json` (или `lib/config.dart`).
5. В Supabase: Authentication → Providers → Email → выключите «Confirm email».
6. `flutter pub get` → F5 в VS Code («Windows (dev)» или «Android (dev)»).

Подробности для разработчиков и ИИ-агентов — в [AGENTS.md](AGENTS.md).

## Обновления

Релизы публикуются в GitHub Releases (workflow собирает Windows и Android).
Приложение проверяет обновления в «Настройки → Проверить обновления».

## Лицензия

MIT
