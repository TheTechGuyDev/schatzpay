import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data.dart';
import 'ui.dart';

/// Dashboard notifications: payments, refunds, support chats, replies from
/// SchatzPay, account requests, suspensions, verification results,
/// withdrawals and plan notices. The server only returns the ones the
/// member's role may see. Updates live.
class Notices extends ChangeNotifier {
  Notices(this.m) {
    load();
    _ch = sb
        .channel('notices-${m.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'sp_notices',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'merchant_id', value: m.id),
          callback: (_) => _soon(),
        )
        .subscribe();
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => load());
  }

  final Merchant m;
  List<Map<String, dynamic>> items = [];
  RealtimeChannel? _ch;
  Timer? _poll;
  Timer? _deb;

  /// Dashboard page index for each kind of notice.
  static int pageOf(String page) => switch (page) {
        'payments' => 1,
        'refunds' => 2,
        'support' => 7,
        'contact' => 9,
        'accounts' => 11,
        'settings' => 6,
        _ => 0,
      };

  int get unread => items.where((n) => n['read'] != true).length;

  int unreadFor(int pageIndex) =>
      items.where((n) => n['read'] != true && pageOf('${n['page']}') == pageIndex).length;

  void _soon() {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 400), load);
  }

  Future<void> load() async {
    try {
      final r = await sb.rpc('sp_notices', params: {'p_merchant': m.id});
      items = [for (final e in r as List) Map<String, dynamic>.from(e as Map)];
      notifyListeners();
    } catch (_) {}
  }

  /// Marks everything for one page (or everything when [pageIndex] is null).
  Future<void> markRead({int? pageIndex, List<String>? ids}) async {
    final pick = ids ??
        [
          for (final n in items)
            if (n['read'] != true && (pageIndex == null || pageOf('${n['page']}') == pageIndex)) '${n['id']}'
        ];
    if (pick.isEmpty) return;
    for (final n in items) {
      if (pick.contains('${n['id']}')) n['read'] = true;
    }
    notifyListeners();
    try {
      await sb.rpc('sp_notices_mark_read', params: {'p_merchant': m.id, 'p_ids': pick});
    } catch (_) {}
  }

  Future<void> markAll() async {
    for (final n in items) {
      n['read'] = true;
    }
    notifyListeners();
    try {
      await sb.rpc('sp_notices_mark_read', params: {'p_merchant': m.id, 'p_ids': null});
    } catch (_) {}
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _poll?.cancel();
    _deb?.cancel();
    super.dispose();
  }
}

/// A small red count bubble.
Widget countBubble(int n) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(12)),
      child: Text(n > 99 ? '99+' : '$n',
          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
    );

/// Bell with the unread count. Opens the notification list.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key, required this.notices, required this.onOpenPage});
  final Notices notices;
  final ValueChanged<int> onOpenPage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: notices,
        builder: (context, _) => IconButton(
          tooltip: 'Notifications',
          onPressed: () => showDialog(
            context: context,
            builder: (_) => _NoticeList(notices: notices, onOpenPage: onOpenPage),
          ),
          icon: Stack(clipBehavior: Clip.none, children: [
            const Icon(Icons.notifications_none_rounded, color: ink),
            if (notices.unread > 0) Positioned(right: -10, top: -6, child: countBubble(notices.unread)),
          ]),
        ),
      );
}

class _NoticeList extends StatelessWidget {
  const _NoticeList({required this.notices, required this.onOpenPage});
  final Notices notices;
  final ValueChanged<int> onOpenPage;

  static IconData _icon(String kind) => switch (kind) {
        'payment' => Icons.payments_outlined,
        'refund' => Icons.undo_rounded,
        'support' => Icons.headset_mic_outlined,
        'contact' => Icons.support_agent_rounded,
        'account_request' || 'account_status' => Icons.storefront_rounded,
        'verification' => Icons.verified_user_outlined,
        'withdrawal' => Icons.account_balance_outlined,
        'plan' => Icons.workspace_premium_outlined,
        _ => Icons.notifications_none_rounded,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: notices,
        builder: (context, _) => AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          title: Row(children: [
            const Expanded(child: Text('Notifications')),
            if (notices.unread > 0)
              TextButton(onPressed: notices.markAll, child: const Text('Mark all as read')),
          ]),
          content: SizedBox(
            width: 460,
            height: 480,
            child: notices.items.isEmpty
                ? const Empty(Icons.notifications_none_rounded, 'No notifications', 'New activity shows here.')
                : ListView.separated(
                    itemCount: notices.items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, color: line),
                    itemBuilder: (_, i) {
                      final n = notices.items[i];
                      final unread = n['read'] != true;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        leading: CircleAvatar(
                          backgroundColor: tint,
                          child: Icon(_icon('${n['kind']}'), color: brand, size: 20),
                        ),
                        title: Text('${n['title']}',
                            style: TextStyle(color: ink, fontWeight: unread ? FontWeight.w800 : FontWeight.w500)),
                        subtitle: Text('${n['body'] ?? ''}\n${when(n['created_at'])}',
                            style: const TextStyle(color: soft, fontSize: 12.5)),
                        isThreeLine: true,
                        trailing: unread
                            ? const Icon(Icons.circle, color: brand, size: 10)
                            : null,
                        onTap: () {
                          notices.markRead(ids: ['${n['id']}']);
                          Navigator.pop(context);
                          onOpenPage(Notices.pageOf('${n['page']}'));
                        },
                      );
                    },
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
}
