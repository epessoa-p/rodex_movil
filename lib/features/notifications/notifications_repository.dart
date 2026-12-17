import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/providers.dart';

/// Aviso calculado por el servidor (stock bajo, cuotas vencidas, etc.).
class AppAlert {
  final String key;
  final String icon; // clase bi-* de la web (se traduce a un icono Material)
  final String severity; // danger | warning | info
  final String title;
  final String text;
  final int count;
  final String? appRoute;

  const AppAlert({
    required this.key,
    required this.icon,
    required this.severity,
    required this.title,
    required this.text,
    required this.count,
    this.appRoute,
  });

  factory AppAlert.fromJson(Map<String, dynamic> j) => AppAlert(
    key: (j['key'] as String?) ?? '',
    icon: (j['icon'] as String?) ?? '',
    severity: (j['severity'] as String?) ?? 'info',
    title: (j['title'] as String?) ?? '',
    text: (j['text'] as String?) ?? '',
    count: (j['count'] as num?)?.toInt() ?? 0,
    appRoute: j['app_route'] as String?,
  );
}

/// Novedad de Rodex (lo nuevo y lo mejorado).
class SystemUpdateItem {
  final int id;
  final String title;
  final String kind; // feature | improvement | fix
  final String kindLabel;
  final String? version;
  final String body;
  final String ago;
  final bool unread;

  const SystemUpdateItem({
    required this.id,
    required this.title,
    required this.kind,
    required this.kindLabel,
    this.version,
    required this.body,
    required this.ago,
    required this.unread,
  });

  factory SystemUpdateItem.fromJson(Map<String, dynamic> j) => SystemUpdateItem(
    id: (j['id'] as num).toInt(),
    title: (j['title'] as String?) ?? '',
    kind: (j['kind'] as String?) ?? 'feature',
    kindLabel: (j['kind_label'] as String?) ?? 'Novedad',
    version: j['version'] as String?,
    body: (j['body'] as String?) ?? '',
    ago: (j['ago'] as String?) ?? '',
    unread: j['unread'] == true,
  );
}

class NotificationsData {
  final List<AppAlert> alerts;
  final List<SystemUpdateItem> updates;
  final int unreadUpdates;

  const NotificationsData({
    this.alerts = const [],
    this.updates = const [],
    this.unreadUpdates = 0,
  });

  /// Número del badge de la campanita.
  int get badge => alerts.length + unreadUpdates;

  factory NotificationsData.fromJson(Map<String, dynamic> j) =>
      NotificationsData(
        alerts: ((j['alerts'] as List?) ?? [])
            .map((e) => AppAlert.fromJson(e as Map<String, dynamic>))
            .toList(),
        updates: ((j['updates'] as List?) ?? [])
            .map((e) => SystemUpdateItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        unreadUpdates: (j['unread_updates'] as num?)?.toInt() ?? 0,
      );
}

class NotificationsRepository {
  final ApiClient _api;
  NotificationsRepository(this._api);

  Future<NotificationsData> fetch() async {
    final d = await _api.get('/notifications') as Map<String, dynamic>;
    return NotificationsData.fromJson(d);
  }

  Future<void> markUpdatesSeen() async {
    await _api.post('/notifications/updates/seen');
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>(
  (ref) => NotificationsRepository(ref.read(apiClientProvider)),
);

/// Avisos + novedades. Se refresca al abrir la pantalla de notificaciones y
/// al volver la app del segundo plano (ver main.dart).
final notificationsProvider = FutureProvider<NotificationsData>(
  (ref) => ref.read(notificationsRepositoryProvider).fetch(),
);
