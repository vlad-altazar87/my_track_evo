# AGENTS.md — My Track Evo

Руководство для ИИ-агентов и разработчиков, работающих над этим проектом.

## Что это

**My Track Evo** — кроссплатформенный трекер задач для **Windows и Android**
с облачной базой данных. Пользователь создаёт профиль (e-mail + пароль),
данные хранятся в его личном пространстве Supabase и доступны с любого
устройства после входа.

Автор проекта: Vladimir Deryabov (vladimir.deryabov@yandex.ru).

## Стек технологий

| Слой | Технология |
|---|---|
| UI / клиент | **Flutter 3.50+ / Dart 3**, Material 3 через `package:material_ui` (в SDK 3.50 `flutter/material.dart` устарел) |
| Платформы | Windows (desktop), Android (minSdk 21+) |
| Бэкенд | **Supabase** (бесплатный тариф): PostgreSQL + Auth + Storage + Realtime |
| Состояние | **provider** (ChangeNotifier): `AppState`, `ThemeProvider` |
| Картинки | Supabase Storage (приватный бакет `card-images`), `file_picker` (проводник), `pasteboard` (буфер обмена) |
| Локальные настройки | `shared_preferences` (выбранная тема) |
| Обновления | GitHub Releases + `http`, `package_info_plus`, `open_filex`, `path_provider` |
| CI/CD | GitHub Actions (`.github/workflows/release.yml`) |

## Функциональные требования (реализованы)

1. **Профиль**: регистрация/вход (e-mail = логин, пароль ≥ 6 символов).
   При регистрации триггер БД создаёт профиль. Удаление профиля — в настройках
   (RPC `delete_account()`, двойное подтверждение, каскадное удаление данных).
2. **Разделы**: создание, переименование, удаление (меню в drawer),
   перемещение перетаскиванием за ручку (Windows и Android; порядок
   сохраняется в `sections.position`).
3. **Доска раздела**: три столбца «Сделать» (`todo`), «В процессе» (`doing`),
   «Готово» (`done`). Карточку можно создать в любом столбце (кнопка «+»
   в заголовке столбца или FAB). Перемещение — drag-and-drop
   (мышью на Windows, долгим нажатием на Android) или сменой столбца
   в редакторе карточки. Перетаскивание на другую карточку вставляет
   перетаскиваемую на её позицию — так меняется порядок внутри столбца
   (позиции перенумеровываются и сохраняются в `cards.position`).
4. **Отметки времени**: `created_at` («Создана») ставится при создании;
   `started_at` («Начата») — при попадании в «В процессе» (снимается при уходе);
   `done_at` («Сделана») — при попадании в «Готово» (снимается при уходе);
   `archived_at` («В архиве») — при переносе в архив.
5. **Три вида отображения** (переключатель кнопками), во всех —
   drag-and-drop карточек между столбцами: «Только список» (три столбца
   списков; у карточки с картинкой — круглое превью), «Расширенный вид»
   (канбан), «Плитка» (три столбца, внутри каждого — сетка квадратных
   карточек: картинка или цветная заглушка с названием поверх).
   На узком экране (<860 px, мобильный режим) показывается один столбец
   на всю ширину; переключение между столбцами — кнопками с иконками
   и счётчиками. Кнопка-переключатель принимает перетаскиваемую карточку
   (смена столбца drag-and-drop). Панель видов и «Архив» — только иконки;
   FAB создаёт карточку в открытом столбце; кнопки редактора карточки
   на узком экране располагаются в два ряда. В «Плитке» картинка
   показывается целиком (`BoxFit.contain`), в расширенном виде картинка
   целиком расположена справа от текста. В «Списке» и «Плитке» видно
   состояние карточки («Создана» / «В процессе» / «Готово»,
   `CardStatusX.stateLabel`).
6. **Карточка**: один клик открывает окно с названием, описанием, картинкой.
   Картинка JPG/PNG — из проводника или буфера обмена, при создании или
   изменении. Без картинки — выбор одного из 10 базовых цветов
   (по умолчанию серый, палитра `AppCardColors`).
   Кнопки: «Удалить», «Изменить» (сохранить), «Архив».
   В редакторе картинка показывается целиком (`BoxFit.contain`); клик по
   ней открывает полноэкранный просмотр с масштабированием
   (`ImageViewer`, `InteractiveViewer`) на Windows и Android.
7. **Архив**: у каждого раздела свой архив, не виден на доске, открывается
   кнопкой «Архив» с числом карточек в архиве (как счётчики столбцов;
   на узком экране — бейдж на иконке). Карточка получает отметку
   «В архиве» с датой. Из архива можно вернуть или удалить карточку.
8. **Поиск**: строка поиска по всем разделам и архивам
   (title/description, ilike). Клик по найденной карточке переходит к ней:
   открывает её раздел на доске (на узком экране — нужный столбец) или
   архив раздела; редактор карточки автоматически не открывается.
9. **Темы**: три базовые цветовые темы — Светлая, Тёмная, Океан
   (`AppThemeKind`), выбор в настройках, сохраняется локально.
10. **Синхронизация**: Supabase Realtime (postgres_changes) обновляет
    состояние при изменениях с других устройств. При возврате приложения
    из фона (`AppLifecycleListener.onResume` → `AppState.syncNow()`)
    канал переподписывается и данные дочитываются — на Android изменения
    появляются без перезапуска приложения; при обрыве канала —
    автопереподписка через 5 с.

## Структура проекта

```
lib/
  main.dart                 # вход, Supabase.initialize, провайдеры, auth-gate
  config.dart               # SUPABASE_URL / SUPABASE_ANON_KEY / GITHUB_REPO
                            # (dart-define или defaultValue; валидация https-URL)
  models/                   # Section, TaskCard (+ CardStatus)
  services/
    auth_service.dart       # регистрация/вход/выход/удаление аккаунта
    data_service.dart       # CRUD разделов/карточек, поиск
    storage_service.dart    # картинки: upload/download/delete + кэш в памяти и на диске
    clipboard_service.dart  # картинка из буфера обмена (pasteboard)
    update_service.dart     # GitHub Releases: проверка, скачивание, установка
  state/
    app_state.dart          # разделы/карточки/архив, realtime, BoardView, mobileColumn
    theme_provider.dart     # выбранная тема (shared_preferences)
  theme/app_themes.dart     # 3 темы + 10 цветов карточек (AppCardColors)
  screens/                  # auth, home (drawer разделов), board (3 вида),
                            # card_editor (диалог), archive, search, settings, setup
  widgets/                  # CardImage, ImageViewer, DateChips, CardColorPicker
test/                       # модели, валидация конфига, мобильная доска
supabase/schema.sql         # ВСЯ схема БД: таблицы, RLS, storage, RPC, realtime
.github/workflows/release.yml  # сборка Windows + Android и публикация релиза
.vscode/                    # launch.json / tasks.json для dev-запуска
```

## База данных (Supabase)

Схема полностью в `supabase/schema.sql` (идемпотентна). Таблицы:
- `profiles` (id → auth.users, display_name)
- `sections` (user_id, name, position)
- `cards` (section_id, user_id, title, description, status, color,
  image_path, position, created_at, started_at, done_at, archived_at)

**RLS обязателен**: каждая таблица фильтрует `user_id = auth.uid()`.
Никогда не отключайте RLS и не используйте service_role-ключ в клиенте.
Бакет `card-images` приватный; путь файла `<uid>/<cardId>.<ext>`,
политика storage проверяет первый сегмент пути = uid.
Удаление аккаунта — только через RPC `delete_account()` (security definer).

## Конфигурация и запуск (dev)

Параметры задаются через `--dart-define` (уже прописаны в `.vscode/launch.json`)
либо в `defaultValue` в `lib/config.dart` (реальные значения проекта уже заполнены):
- `SUPABASE_URL`, `SUPABASE_ANON_KEY` — Dashboard → Settings → API;
- `GITHUB_REPO` — `owner/repo` для проверки обновлений.

CI-сборки не передают `SUPABASE_URL`/`SUPABASE_ANON_KEY`: используются
публичные `defaultValue` из `lib/config.dart` (неверное значение в секрете
`SUPABASE_URL` сломало вход в релизах v1.1.0/v1.1.1). `AppConfig.isValidProjectUrl`
требует абсолютный https-URL — при мусоре вместо адреса показывается SetupScreen.

В Supabase Dashboard рекомендуется отключить «Confirm email»
(Authentication → Providers → Email), чтобы вход работал сразу после регистрации.

Команды (пути к SDK на этой машине: `S:\SDK\flutter`, Android SDK `S:\SDK\android-sdk`):

```
flutter pub get
flutter run -d windows --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter run -d <android-device-id> --dart-define=...      # adb devices / flutter devices
flutter analyze
flutter test
flutter build windows --release
flutter build apk --release
```

В VS Code: F5 → конфигурации «Windows (dev)» / «Android (dev)».
Расширения: Dart-Code.dart-code, Dart-Code.flutter (см. .vscode/extensions.json).

## Обновления клиентов

Механизм: **GitHub Releases**. Тег `vX.Y.Z` запускает workflow, который
собирает Windows-архив и Android APK и прикрепляет их к релизу.
Клиент (`UpdateService`) сравнивает версию из `pubspec.yaml`
(`package_info_plus`) с `tag_name` последнего релиза:
- **Windows**: скачивает `.exe`/`.zip` в «Загрузки» и открывает;
- **Android**: скачивает APK и открывает системным установщиком
  (нужны `REQUEST_INSTALL_PACKAGES` и FileProvider — уже настроены).
Версия в `pubspec.yaml` (`version: X.Y.Z+N`) должна повышаться перед тегом.

**SmartScreen на Windows**: сборки не подписаны сертификатом издателя
(Authenticode), поэтому при запуске скачанного обновления Windows показывает
«Windows защитила ваш компьютер» → «Подробнее» → «Выполнить в любом случае».
Полностью убрать предупреждение можно только платным сертификатом подписи
кода; в окне обновления приложения (настройки) показано пояснение для
пользователя, инструкция также в README.

**Подпись Android-релизов**: постоянный release-keystore
`android/app/release.keystore` + `android/key.properties` (оба файла
в `.gitignore`, не коммитить; хранить резервную копию — без них нельзя
выпускать обновления поверх установленного приложения). Gradle берёт
подпись из `key.properties`; CI восстанавливает оба файла из секретов
`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`,
`ANDROID_KEY_ALIAS`. Без `key.properties` release собирается с debug-подписью
(только для локальной отладки — такие APK несовместимы с релизными).
Сборки до v1.1.1 подписаны debug-ключом: переход на релизную подпись
потребовал одноразового удаления приложения (данные в облаке сохранились).

## Правила для агентов

- Язык UI и комментариев — **русский**; идентификаторы кода — английские.
- Material 3, скругления 12–20, темы только через `AppThemeKind`;
  не хардкодить цвета интерфейса (цвета карточек — только `AppCardColors`).
- Все мутации данных идут через `AppState` → сервисы → Supabase;
  не обращаться к Supabase напрямую из виджетов.
- Даты хранить в UTC (`timestamptz`), показывать локальные (`formatDate`).
- После изменений запускать `flutter analyze`; тесты — `flutter test`.
- Не коммитить секреты: anon-ключ публичный по природе, но service_role-ключ
  запрещён в коде и конфигурации клиента; release-keystore и key.properties
  также запрещены к коммиту (уже в .gitignore).
- Windows-сборка требует VS Build Tools 2022 (workload VCTools);
  Android — JDK 17 и Android SDK (platform-tools, platforms;android-36, build-tools).
