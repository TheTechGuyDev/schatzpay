import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'data.dart';

/// Customer support alerts for the merchant dashboard: a sound, a browser
/// notification and a count on the Customer Support menu when
///  - a customer asks for a person (Active Customers),
///  - a customer replies on a case I am answering, or
///  - a customer replies on a Pending case.
/// Works while the dashboard is open (also in a background tab).
class SupportAlerts extends ChangeNotifier {
  SupportAlerts(this.m) {
    _start();
  }

  final Merchant m;
  int count = 0;
  RealtimeChannel? _ch;
  Timer? _deb;
  Timer? _poll;
  final Set<String> _waiting = {};
  bool _ready = false;
  final String _baseTitle = web.document.title;

  String get permission {
    try {
      return web.Notification.permission;
    } catch (_) {
      return 'unsupported';
    }
  }

  bool get canAsk => permission == 'default';

  Future<void> askPermission() async {
    try {
      await web.Notification.requestPermission().toDart;
    } catch (_) {}
    _beep(quiet: true); // unlocks sound after the click
    notifyListeners();
  }

  void _start() {
    final f = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'merchant_id', value: m.id);
    _ch = sb
        .channel('alerts-${m.id}')
        .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'support_cases',
            filter: f,
            callback: (p) => _caseChanged(p.newRecord))
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'support_messages',
            filter: f,
            callback: (p) => _message(p.newRecord))
        .subscribe();
    _refresh(first: true);
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  /// Count = customers waiting + my cases and Pending cases where the
  /// customer wrote last.
  Future<void> _refresh({bool first = false}) async {
    try {
      final r = await Future.wait([
        sb.rpc('sp_support_cases', params: {'p_merchant': m.id, 'p_tab': 'active'}),
        sb.rpc('sp_support_cases', params: {'p_merchant': m.id, 'p_tab': 'answering'}),
        sb.rpc('sp_support_cases', params: {'p_merchant': m.id, 'p_tab': 'pending'}),
      ]);
      final active = (r[0] as List);
      final mine = (r[1] as List).where((x) => x['mine'] == true && x['last_sender'] == 'customer');
      final pend = (r[2] as List).where((x) => x['last_sender'] == 'customer');
      count = active.length + mine.length + pend.length;
      if (first) {
        _waiting
          ..clear()
          ..addAll(active.map((x) => '${x['id']}'));
        _ready = true;
      }
      try {
        web.document.title = count > 0 ? '($count) $_baseTitle' : _baseTitle;
      } catch (_) {}
      notifyListeners();
    } catch (_) {}
  }

  void _soon() {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 500), _refresh);
  }

  void _caseChanged(Map<String, dynamic> c) {
    final id = '${c['id']}';
    if (c['status'] == 'waiting') {
      if (_ready && _waiting.add(id)) {
        _alert('A customer needs help', 'Someone is waiting in Active Customers.');
      }
    } else {
      _waiting.remove(id);
    }
    _soon();
  }

  Future<void> _message(Map<String, dynamic> msg) async {
    if (msg['sender'] != 'customer') {
      _soon();
      return;
    }
    try {
      final c = await sb
          .from('support_cases')
          .select('status, assigned_to')
          .eq('id', '${msg['case_id']}')
          .maybeSingle();
      if (c != null) {
        final mineNow = c['status'] == 'answering' && c['assigned_to'] == myId;
        if (mineNow || c['status'] == 'pending') {
          _alert(mineNow ? 'New message from your customer' : 'Reply on a Pending case', '${msg['body'] ?? ''}');
        }
      }
    } catch (_) {}
    _soon();
  }

  void _alert(String title, String body) {
    _beep();
    try {
      if (permission == 'granted') {
        web.Notification(
          'SchatzPay · $title',
          web.NotificationOptions(
            body: body.length > 140 ? '${body.substring(0, 140)}…' : body,
            tag: 'schatzpay-support',
          ),
        );
      }
    } catch (_) {}
  }

  /// Two short soft tones made in the browser (no sound file needed).
  void _beep({bool quiet = false}) {
    try {
      final ctx = web.AudioContext();
      final t = ctx.currentTime;
      for (final (i, f) in [(0, 880.0), (1, 1175.0)]) {
        final o = ctx.createOscillator();
        final g = ctx.createGain();
        o.type = 'sine';
        o.frequency.value = f;
        o.connect(g);
        g.connect(ctx.destination);
        final s = t + i * 0.18;
        g.gain.setValueAtTime(0.0001, s);
        g.gain.exponentialRampToValueAtTime(quiet ? 0.0002 : 0.25, s + 0.02);
        g.gain.exponentialRampToValueAtTime(0.0001, s + 0.3);
        o.start(s);
        o.stop(s + 0.32);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _deb?.cancel();
    _poll?.cancel();
    try {
      web.document.title = _baseTitle;
    } catch (_) {}
    super.dispose();
  }
}
