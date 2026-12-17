import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api_client.dart';
import 'notifications_repository.dart';

/// Notificaciones: pestaña Avisos (lo que requiere atención, calculado por el
/// servidor según permisos y plan) y pestaña Novedades (lo nuevo en Rodex).
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  bool _markedSeen = false;
  bool _tabChosen = false;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTab);
    // Datos frescos al entrar (después del primer frame: nada de tocar
    // providers del padre durante initState).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(notificationsProvider);
    });
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tabs.indexIsChanging && _tabs.index == 1) _markSeen();
  }

  /// Al ver la pestaña Novedades se marcan como vistas (una vez por visita).
  Future<void> _markSeen() async {
    final data = ref.read(notificationsProvider).valueOrNull;
    if (_markedSeen || data == null || data.unreadUpdates == 0) return;
    _markedSeen = true;
    try {
      await ref.read(notificationsRepositoryProvider).markUpdatesSeen();
      if (mounted) ref.invalidate(notificationsProvider);
    } on ApiException {
      _markedSeen = false; // se reintenta la próxima vez
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(notificationsProvider);
    final data = async.valueOrNull;

    // Sin avisos pero con novedades sin leer: abrir directo en Novedades.
    if (!_tabChosen && data != null) {
      _tabChosen = true;
      if (data.alerts.isEmpty && data.unreadUpdates > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tabs.animateTo(1);
        });
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(child: _TabLabel('Avisos', data?.alerts.length ?? 0)),
            Tab(child: _TabLabel('Novedades', data?.unreadUpdates ?? 0)),
          ],
        ),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(
          message: e is ApiException
              ? e.message
              : 'No se pudieron cargar las notificaciones.',
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
        data: (d) => TabBarView(
          controller: _tabs,
          children: [
            _AlertsTab(alerts: d.alerts),
            _UpdatesTab(updates: d.updates),
          ],
        ),
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  final String text;
  final int count;
  const _TabLabel(this.text, this.count);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      if (count > 0) ...[
        const SizedBox(width: 6),
        Badge(label: Text(count > 9 ? '9+' : '$count')),
      ],
    ],
  );
}

Future<void> _refresh(WidgetRef ref) async {
  ref.invalidate(notificationsProvider);
  try {
    await ref.read(notificationsProvider.future);
  } catch (_) {}
}

class _AlertsTab extends ConsumerWidget {
  final List<AppAlert> alerts;
  const _AlertsTab({required this.alerts});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: alerts.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 80),
                _Empty(
                  icon: Icons.check_circle_outline,
                  color: Colors.green,
                  title: 'Todo en orden',
                  text: 'No hay nada pendiente por ahora.',
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: alerts.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) => _AlertTile(alert: alerts[i]),
            ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  final AppAlert alert;
  const _AlertTile({required this.alert});

  static Color colorFor(String severity) => switch (severity) {
    'danger' => const Color(0xFFD32F2F),
    'warning' => const Color(0xFFEF8F00),
    _ => const Color(0xFF1976D2),
  };

  /// Icono Material equivalente a la clase bi-* que manda el servidor.
  static IconData iconFor(AppAlert a) => switch (a.key) {
    'stock_out' => Icons.inventory_2_outlined,
    'stock_low' => Icons.trending_down,
    'loans_overdue' => Icons.swap_horiz,
    'credit_overdue' ||
    'wo_overdue' ||
    'rental_overdue' => Icons.event_busy_outlined,
    'payables_old' => Icons.payments_outlined,
    'appointments_today' => Icons.event_outlined,
    'wo_finished' => Icons.task_alt,
    'cash_open_old' => Icons.point_of_sale_outlined,
    'price_alerts' => Icons.trending_up,
    'board_tasks' => Icons.checklist,
    'subscription' => Icons.credit_card,
    _ => Icons.notifications_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final color = colorFor(alert.severity);
    final route = alert.appRoute;
    return ListTile(
      key: Key('alert-${alert.key}'),
      onTap: route == null ? null : () => context.push(route),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .12),
        foregroundColor: color,
        child: Icon(iconFor(alert), size: 22),
      ),
      title: Text(
        alert.title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        route == null ? '${alert.text}\nRevísalo en la web.' : alert.text,
      ),
      isThreeLine: route == null,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          '${alert.count}',
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _UpdatesTab extends ConsumerWidget {
  final List<SystemUpdateItem> updates;
  const _UpdatesTab({required this.updates});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: updates.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 80),
                _Empty(
                  icon: Icons.campaign_outlined,
                  color: Colors.blueGrey,
                  title: 'Aún no hay novedades',
                  text: 'Aquí verás lo nuevo y lo mejorado en Rodex.',
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              itemCount: updates.length,
              itemBuilder: (_, i) => _UpdateCard(update: updates[i]),
            ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  final SystemUpdateItem update;
  const _UpdateCard({required this.update});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color color, IconData icon) = switch (update.kind) {
      'improvement' => (const Color(0xFF2E7D32), Icons.upgrade),
      'fix' => (Colors.blueGrey, Icons.build_outlined),
      _ => (scheme.primary, Icons.auto_awesome),
    };
    return Card(
      key: Key('update-${update.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      color: update.unread
          ? scheme.primaryContainer.withValues(alpha: .35)
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 14, color: color),
                      const SizedBox(width: 4),
                      Text(
                        update.kindLabel,
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (update.version != null && update.version!.isNotEmpty)
                  Text(
                    'v${update.version}',
                    style: TextStyle(color: scheme.outline, fontSize: 12),
                  ),
                Text(
                  update.ago,
                  style: TextStyle(color: scheme.outline, fontSize: 12),
                ),
                if (update.unread)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Nuevo',
                      style: TextStyle(
                        color: scheme.onPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              update.title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            if (update.body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(update.body),
            ],
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  const _Empty({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32),
    child: Column(
      children: [
        Icon(icon, size: 56, color: color),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.outline),
        ),
      ],
    ),
  );
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, size: 48, color: Colors.black38),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}
