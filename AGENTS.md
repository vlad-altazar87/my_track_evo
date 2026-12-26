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
| Уведомления | `flutter_local_notifications` (Android + Windows), `timezone`; почта — Edge Function `notify` + pg_cron + SMTP |
| CI/CD | GitHub Actions (`.github/workflows/release.yml`), Inno Setup (`installer/setup.iss`) |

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
   списков; у карточки с картинкой — круглое превью; вторая строка —
   дедлайн, если задан), «Расширенный вид» (канбан; дедлайн — чипом
   в DateChips), «Плитка» (три столбца, внутри каждого — сетка квадратных
   карточек: либо картинка целиком без текста, либо монотонный выбранный
   цвет с названием по центру тела плитки).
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
   Картинка JPG/PNG — из проводника, при создании или изменении; вставка
   из буфера обмена — только на Windows. Перед сохранением картинка
   уменьшается до 1920 px по длинной стороне и пережимается
   (`image_compress_service.dart`, `image` package, в изоляте): JPEG q82,
   PNG остаётся PNG. BMP из буфера обмена Windows всегда конвертируется
   в PNG (даже если пережатие не выигрывает по размеру); нечитаемый BMP
   отклоняется с ошибкой. Редактор принимает только целые JPEG/PNG
   (проверка после сжатия) — битый файл не попадает в облако под чужим
   расширением. В настройках кнопка «Проверить картинки»
   (`image_diagnostics_service.dart`) скачивает файлы всех карточек
   (доска + архив, 4 потока, сначала кэш памяти) и показывает отчёт с причиной
   по каждой проблемной карточке (BMP под чужим расширением, обрезанный
   файл, 403/404/сеть). При замене картинки путь в Storage всегда новый
   (`<uid>/<cardId>_<время>.<ext>`), старый файл удаляется — другие
   устройства не показывают старую картинку из кэша. Скачивание потоковое
   (`downloadStream`): таймаут простоя 15 с сбрасывается на каждый чанк,
   общий предел загрузки 120 с (и таймауты 5 с на операции с дисковым кэшем),
   состояние загрузки по пути общее (`StorageService` — `ChangeNotifier`):
   спиннер только во время первичной загрузки, при ошибке — заглушка с
   причиной (`StorageFailure`: сеть/403/404/битый файл) и кнопкой
   «Повторить». Сетевые и серверные ошибки повторяются автоматически
   (1, 2, 4 с), при восстановлении связи/`syncNow()` — `retryFailedNetworks()`.
   Байты JPEG/PNG проверяются на целостность (сигнатура + EOI/IEND) до
   записи в кэш и при чтении с диска; битый кэш удаляется и перекачивается.
   Диагностика — логи с префиксами `Storage:`, `Очередь картинок:`,
   `CardImage:` (путь, время, HTTP-код и текст ошибки).
   Кнопка «В распорядок дня»
   добавляет карточку на суточную шкалу (см. п. 12). Без картинки — выбор одного из 10 базовых цветов
   (по умолчанию серый, палитра `AppCardColors`).
   Кнопки: «Удалить», «Изменить» (сохранить), «Архив», «Дедлайн»
   (выбор даты и времени, `cards.deadline`, отображается в канбане
   и списке; просроченный — красным).
   В редакторе картинка показывается целиком (`BoxFit.contain`); клик по
   ней открывает полноэкранный просмотр с масштабированием
   (`ImageViewer`, `InteractiveViewer`) на Windows и Android.
7. **Архив**: у каждого раздела свой архив, не виден на доске, открывается
   кнопкой «Архив» с числом карточек в архиве (как счётчики столбцов;
   на узком экране — бейдж на иконке). Карточка получает отметку
   «В архиве» с датой. Из архива можно вернуть или удалить карточку.
8. **Поиск**: строка поиска по всем разделам и архивам
   (title/description, ilike; без сети — поиск по локальному кэшу).
   Клик по найденной карточке переходит к ней: открывает её раздел
   на доске (на узком экране — нужный столбец) или архив раздела;
   редактор автоматически не открывается. Найденная карточка
   подсвечивается на доске рамкой с автопрокруткой (гаснет через 4 с,
   `AppState.highlightCard`).
9. **Темы**: три базовые цветовые темы — Светлая, Тёмная, Океан
   (`AppThemeKind`), выбор в настройках, сохраняется локально.
10. **Синхронизация**: Supabase Realtime (postgres_changes) обновляет
    состояние при изменениях с других устройств. При возврате приложения
    из фона (`AppLifecycleListener.onResume` → `AppState.syncNow()`)
    канал переподписывается и данные дочитываются — на Android изменения
    появляются без перезапуска приложения; при обрыве канала —
    автопереподписка через 5 с.
11. **Офлайн-режим**: при старте данные показываются из локального кэша
    (`LocalCacheService`, JSON в application support), сеть дочитывает
    их фоном — без зависшего спиннера. Изменения без сети применяются
    локально, помечаются «грязными» (upsert при появлении связи),
    удаления — tombstone-очередью, картинки — очередью загрузки в Storage.
    Создание/изменение/перемещение/архивация/удаление карточек —
    local-first (оптимистично): UI обновляется сразу, картинка пишется в
    кэш и очередь, облако синхронизируется фоном (`_flushPending`), поэтому
    создание карточки с картинкой мгновенное даже на медленной сети.
    Досылка очереди сначала выгружает картинки, затем разделы и карточки;
    каждая картинка очереди обрабатывается независимо (ошибка одной не
    блокирует остальные), карточка с ещё не загруженной картинкой ждёт
    следующего прохода. Сетевые ошибки отличаются от `403/404/400` и не
    переводят приложение в «офлайн»; если файл очереди пропал или повреждён,
    у карточки очищается `image_path`, чтобы не отправить битую ссылку.
    Все сетевые операции Storage ограничены таймаутами (удаление 15 с,
    загрузка 30 с; скачивание — таймаут простоя 15 с на чанк, общий предел
    120 с), глобальный HTTP-клиент
    Supabase (`IOClient`) — `connectionTimeout` и `idleTimeout` 15 с: зависшие
    на Android сокеты (смена Wi-Fi ↔ мобильная сеть) не блокируют загрузку
    картинок. После `refresh()` картинки догружаются в кэш (`_precacheImages`).
    Индикатор **Online** в AppBar: зелёная лампочка — связь есть,
    красная — нет (пинг `/auth/v1/health` каждые 15 с).
12. **Распорядок дня**: кнопка в AppBar открывает полноэкранный экран
    (`ScheduleScreen`) со шкалой 00:00–24:00 по 30 минут. Карточки
    попадают туда кнопкой «В распорядок дня» в редакторе
    (`cards.schedule_start/schedule_end` — минуты от полуночи);
    по умолчанию карточка встаёт на текущее время + 30 минут
    (округление вверх до сетки 30 минут, длительность 30 минут),
    перетаскиваются по шкале и растягиваются за нижний край.
13. **Вход**: галочка «Запомнить меня» (без неё сессия очищается при
    следующем запуске) и сброс пароля по коду из письма: шаблон Supabase
    «Reset password» должен содержать `{{ .Token }}`; приложение вызывает
    `resetPasswordForEmail` → `verifyOTP(recovery)` → `updateUser`.
14. **Сплэш**: при запуске 2 секунды показывается `logo.jpeg`
    (Flutter-экран `_SplashGate` в main.dart; на Android также нативный
    launch_background с логотипом).
15. **Иконки**: во всех сборках — `logo.jpeg` из корня проекта
    (windows/runner/resources/app_icon.ico, mipmap/ic_launcher.png).
16. **Резервная копия (Windows)**: в настройках экспорт/импорт базы —
    JSON со всеми разделами, карточками, архивом и картинками (base64).
    Импорт upsert-ит по id (ничего не удаляет), переписывает записи
    и пути картинок на текущего пользователя (`BackupService` →
    `AppState.importBackup`).
17. **Оповещения**: настройки «за сколько минут» и каналы (пуш/почта)
    отдельно для дедлайнов и распорядка дня (`notification_settings`).
    Пуш — локальные уведомления (`NotificationService`,
    `flutter_local_notifications`): Android приходит и при закрытом
    приложении (распорядок — ежедневно), Windows — пока приложение
    запущено. Почта — сервер: Edge Function `supabase/functions/notify`
    (SMTP, секреты SMTP_HOST/PORT/USER/PASS) вызывается pg_cron каждую
    минуту (`supabase/notifications_setup.sql`, заполняется вручную);
    журнал `notification_log` защищает от повторной отправки.
18. **Мобильный AppBar**: на узком экране (<860 px) заголовок скрыт —
    кнопки не помещаются вместе с ним; название раздела видно в drawer.

## Структура проекта

```
lib/
  main.dart                 # вход, Supabase.initialize (IOClient с таймаутами), провайдеры, auth-gate
  config.dart               # SUPABASE_URL / SUPABASE_ANON_KEY / GITHUB_REPO
                            # (dart-define или defaultValue; валидация https-URL)
  models/                   # Section, TaskCard (+ CardStatus)
  models/notification_settings.dart # настройки оповещений
  services/
    auth_service.dart       # регистрация/вход/выход/удаление аккаунта,
                            # сброс пароля по коду из письма
    data_service.dart       # CRUD разделов/карточек, поиск,
                            # настройки оповещений
    backup_service.dart     # экспорт/импорт JSON-бэкапа (Windows)
    notification_service.dart # локальные уведомления (Android/Windows)
    storage_service.dart    # картинки: общее состояние/ошибки (ChangeNotifier), upload/download/delete с таймаутами, проверка JPEG/PNG, кэш в памяти и на диске (атомарная запись), автоповторы
    image_compress_service.dart # сжатие/ресайз картинок карточек (image, isolate), определение формата по сигнатуре, BMP→PNG
    image_diagnostics_service.dart # «Проверить картинки»: отчёт о битых файлах в Storage по каждой карточке
    clipboard_service.dart  # картинка из буфера обмена (pasteboard, Windows)
    local_cache_service.dart # офлайн-кэш: снимок данных + очередь изменений
    update_service.dart     # GitHub Releases: проверка, скачивание, установка
  state/
    app_state.dart          # разделы/карточки/архив, realtime, BoardView, mobileColumn
    theme_provider.dart     # выбранная тема (shared_preferences)
  theme/app_themes.dart     # 3 темы + 10 цветов карточек (AppCardColors)
  screens/                  # auth («Запомнить меня», сброс пароля),
                            # home (drawer разделов, Online-индикатор),
                            # board (3 вида, подсветка поиска),
                            # card_editor (диалог), archive, search,
                            # schedule (распорядок дня), settings, setup
  widgets/                  # CardImage (состояние из StorageService, заглушка с «Повторить»), ImageViewer, DateChips, CardColorPicker
test/                       # модели, валидация конфига, мобильная доска, StorageService (валидация картинок, ошибки, кэш), сжатие/BMP, диагностика картинок
supabase/schema.sql         # ВСЯ схема БД: таблицы, RLS, storage, RPC, realtime
supabase/functions/notify/  # Edge Function почтовых оповещений (SMTP)
supabase/notifications_setup.sql # pg_cron-расписание (заполнить вручную)
.github/workflows/release.yml  # сборка Windows + Android и публикация релиза
.vscode/                    # launch.json / tasks.json для dev-запуска
```

## База данных (Supabase)

Схема полностью в `supabase/schema.sql` (идемпотентна). Таблицы:
- `profiles` (id → auth.users, display_name)
- `sections` (user_id, name, position)
- `cards` (section_id, user_id, title, description, status, color,
  image_path, position, created_at, started_at, done_at, archived_at,
  schedule_start, schedule_end — минуты от полуночи для распорядка дня,
  deadline — дедлайн, timestamptz)
- `notification_settings` (user_id PK, deadline_remind_minutes,
  deadline_email/push, schedule_remind_minutes, schedule_email/push,
  tz_offset_minutes — смещение пояса устройства для серверных писем)
- `notification_log` (card_id, kind, channel, due_at, unique-ключ;
  пишет только серверная функция, клиент читает свой журнал)

**RLS обязателен**: каждая таблица фильтрует `user_id = auth.uid()`.
Никогда не отключайте RLS и не используйте service_role-ключ в клиенте.
Бакет `card-images` приватный; путь файла `<uid>/<cardId>.<ext>` (при замене
картинки — `<uid>/<cardId>_<время>.<ext>`, старый файл удаляется),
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
Для сброса пароля в шаблон «Reset password» (Authentication → Emails)
добавьте код `{{ .Token }}` — приложение спрашивает код из письма.
Для существующих баз выполните весь schema.sql повторно — он идемпотентен
(добавит schedule_start/schedule_end, deadline, notification_settings,
notification_log). Для почтовых оповещений разверните Edge Function notify
и выполните notifications_setup.sql (инструкция в README, «Оповещения»).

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
собирает Windows portable-архив, Windows-установщик (Inno Setup,
`installer/setup.iss`, per-user без админа, с uninstall) и Android APK
и прикрепляет их к релизу. Клиент (`UpdateService`) сравнивает версию
из `pubspec.yaml` (`package_info_plus`) с `tag_name` последнего релиза:
- **Windows установленная** (рядом с exe есть `unins000.exe`): скачивает
  setup и запускает его, приложение завершается;
- **Windows portable**: скачивает zip, распаковывает и запускает скрипт,
  который ждёт выхода приложения, заменяет файлы (robocopy) и перезапускает;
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
- Windows-сборка требует VS Build Tools 2022 (workload VCTools + компонент
  C++ ATL — нужен плагину flutter_local_notifications_windows);
  Android — JDK 17 и Android SDK (platform-tools, platforms;android-37, build-tools).
- Android: compileSdk 37, minSdk ≥ 24 и core library desugaring
  (`desugar_jdk_libs`) — требование flutter_local_notifications;
  в манифесте POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, RECEIVE_BOOT_COMPLETED,
  а также receiver'ы плагина `ScheduledNotificationReceiver`,
  `ScheduledNotificationBootReceiver` и `ActionBroadcastReceiver` — без них
  `zonedSchedule()` не даёт ошибки, но уведомления молча не показываются;
  иконка `@mipmap/ic_launcher` закреплена в `res/raw/keep.xml` от R8.
