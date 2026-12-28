/// Настройки оповещений о дедлайнах и распорядке дня.
/// Хранятся в базе (таблица notification_settings) и локально
/// (shared_preferences) — чтобы работать и без сети.
class NotificationSettings {
  const NotificationSettings({
    this.deadlineRemindMinutes = 60,
    this.deadlineEmail = false,
    this.deadlinePush = true,
    this.scheduleRemindMinutes = 15,
    this.scheduleEmail = false,
    this.schedulePush = true,
    this.tzOffsetMinutes = 0,
    this.scheduleClearedDay,
  });

  /// За сколько минут до дедлайна напоминать.
  final int deadlineRemindMinutes;
  final bool deadlineEmail;
  final bool deadlinePush;

  /// За сколько минут до начала карточки в распорядке дня напоминать.
  final int scheduleRemindMinutes;
  final bool scheduleEmail;
  final bool schedulePush;

  /// Смещение часового пояса устройства от UTC в минутах — нужно серверу
  /// для расчёта времени распорядка дня (шкала задана в локальном времени).
  final int tzOffsetMinutes;

  /// Общая для всех устройств отметка дня (yyyy-MM-dd), за который
  /// распорядок актуален или уже очищен. «Очистка в полночь» сверяется
  /// с ней, чтобы не стирать расписание, составленное на другом устройстве.
  final String? scheduleClearedDay;

  factory NotificationSettings.fromMap(Map<String, dynamic> map) =>
      NotificationSettings(
        deadlineRemindMinutes:
            (map['deadline_remind_minutes'] as num?)?.toInt() ?? 60,
        deadlineEmail: map['deadline_email'] as bool? ?? false,
        deadlinePush: map['deadline_push'] as bool? ?? true,
        scheduleRemindMinutes:
            (map['schedule_remind_minutes'] as num?)?.toInt() ?? 15,
        scheduleEmail: map['schedule_email'] as bool? ?? false,
        schedulePush: map['schedule_push'] as bool? ?? true,
        tzOffsetMinutes: (map['tz_offset_minutes'] as num?)?.toInt() ?? 0,
        scheduleClearedDay: map['schedule_cleared_day'] as String?,
      );

  Map<String, dynamic> toMap() => {
        'deadline_remind_minutes': deadlineRemindMinutes,
        'deadline_email': deadlineEmail,
        'deadline_push': deadlinePush,
        'schedule_remind_minutes': scheduleRemindMinutes,
        'schedule_email': scheduleEmail,
        'schedule_push': schedulePush,
        'tz_offset_minutes': tzOffsetMinutes,
        'schedule_cleared_day': scheduleClearedDay,
      };

  NotificationSettings copyWith({
    int? deadlineRemindMinutes,
    bool? deadlineEmail,
    bool? deadlinePush,
    int? scheduleRemindMinutes,
    bool? scheduleEmail,
    bool? schedulePush,
    int? tzOffsetMinutes,
    String? scheduleClearedDay,
  }) =>
      NotificationSettings(
        deadlineRemindMinutes:
            deadlineRemindMinutes ?? this.deadlineRemindMinutes,
        deadlineEmail: deadlineEmail ?? this.deadlineEmail,
        deadlinePush: deadlinePush ?? this.deadlinePush,
        scheduleRemindMinutes:
            scheduleRemindMinutes ?? this.scheduleRemindMinutes,
        scheduleEmail: scheduleEmail ?? this.scheduleEmail,
        schedulePush: schedulePush ?? this.schedulePush,
        tzOffsetMinutes: tzOffsetMinutes ?? this.tzOffsetMinutes,
        scheduleClearedDay: scheduleClearedDay ?? this.scheduleClearedDay,
      );
}
