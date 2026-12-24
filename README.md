# My Track Evo

Кроссплатформенный трекер задач для **Windows** и **Android** с облачной
базой Supabase. Разделы-доски «Сделать / В процессе / Готово», карточки
с картинками и цветами, архив, поиск, три цветовые темы.
На телефоне доска показывает один столбец с переключением кнопками-иконками,
на широком экране — три столбца с drag-and-drop.

## Быстрый старт

1. Создайте бесплатный проект на [supabase.com](https://supabase.com).
2. Выполните `supabase/schema.sql` в SQL Editor проекта.
3. Скопируйте **Project URL** и **anon public key** (Settings → API).
4. Впишите их в `.vscode/launch.json` (или `lib/config.dart`).
   В этом репозитории реальные значения проекта уже заполнены в `lib/config.dart`.
5. В Supabase: Authentication → Providers → Email → выключите «Confirm email».
6. `flutter pub get` → F5 в VS Code («Windows (dev)» или «Android (dev)»).

Подробности для разработчиков и ИИ-агентов — в [AGENTS.md](AGENTS.md).

## Обновления

Релизы публикуются в GitHub Releases (workflow собирает Windows и Android).
Приложение проверяет обновления в «Настройки → Проверить обновления».

Android-релизы подписаны постоянным release-ключом
(`android/app/release.keystore`, в git не попадает). Начиная с v1.1.1
обновления устанавливаются поверх; более старые debug-подписанные сборки
требуют одноразового удаления приложения (данные в Supabase не теряются).

**Windows и SmartScreen.** Сборки не подписаны сертификатом издателя,
поэтому при первом запуске скачанного обновления Windows может показать
окно «Windows защитила ваш компьютер». Это нормальная реакция SmartScreen
на неподписанный файл из интернета: нажмите **«Подробнее» → «Выполнить
в любом случае»**. Полностью убрать предупреждение можно только платным
сертификатом подписи кода (Authenticode).

Для собственного репозитория: CI нужны 4 секрета подписи —
`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`,
`ANDROID_KEY_ALIAS`. Параметры Supabase CI берёт из публичных `defaultValue`
в `lib/config.dart` — секреты для них не нужны.

## Лицензия

MIT
