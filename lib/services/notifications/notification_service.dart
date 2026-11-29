import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../data/models.dart';
import 'reminder_plan.dart';

final notificationServiceProvider = Provider<NotificationService>((ref) => NotificationService());

/// Android'de yerel hatırlatma bildirimleri. Webde hiçbir şey yapmaz
/// (eklenti webde derlenir, bu yüzden çalışma zamanı `kIsWeb` kontrolü yeterli).
///
/// Her veri değişikliğinde tüm bildirimler iptal edilip önümüzdeki 60 gün
/// için gün başına tek bildirim olarak yeniden kurulur. Tam zamanlı alarm
/// izni istememek için `inexactAllowWhileIdle` kullanılır (birkaç dakika
/// sapabilir).
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;
  Future<void>? _running;

  static const _channelId = 'odeme_hatirlatma';
  static const _channelName = 'Ödeme hatırlatmaları';

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init() async {
    if (!supported || _ready) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    await _plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    _ready = true;
  }

  Future<void> resync(FinanceData data, DateTime today) async {
    if (!supported) return;
    // Arka arkaya kayıtlarda iki yeniden kurulum iç içe geçmesin.
    final previous = _running;
    final job = () async {
      if (previous != null) await previous.catchError((_) {});
      await init();
      await _plugin.cancelAll();
      final now = tz.TZDateTime.now(tz.local);
      final plan = buildReminderPlan(data, today);
      var id = 1;
      for (final r in plan) {
        final when = tz.TZDateTime(tz.local, r.date.year, r.date.month, r.date.day, data.settings.reminderHour);
        if (when.isBefore(now)) continue;
        await _plugin.zonedSchedule(
          id: id++,
          title: r.title,
          body: r.body,
          scheduledDate: when,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              _channelName,
              importance: Importance.high,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(r.body),
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    }();
    _running = job;
    await job;
  }
}
