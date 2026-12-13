import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

/// Sign-in for the SchatzPay dashboard. It is a linked device of the
/// owner's SchatzApp (same "web-login" function as SchatzApp Web):
///  * scan a QR code with SchatzApp > Linked Devices, or
///  * type your phone number and the code from Linked Devices > Link with code.
class DashAuth {
  static SupabaseClient get _sb => Supabase.instance.client;
  static const _kDevice = 'schatzpay_dash_device';

  static bool get signedIn => _sb.auth.currentSession != null;

  static Map<String, String> _device() {
    final ua = web.window.navigator.userAgent;
    final browser = ua.contains('Edg/')
        ? 'Edge'
        : ua.contains('Firefox/')
            ? 'Firefox'
            : ua.contains('Chrome/')
                ? 'Chrome'
                : ua.contains('Safari/')
                    ? 'Safari'
                    : 'Browser';
    final os = ua.contains('Windows')
        ? 'Windows'
        : ua.contains('Mac OS X')
            ? 'macOS'
            : ua.contains('Android')
                ? 'Android'
                : ua.contains('iPhone') || ua.contains('iPad')
                    ? 'iOS'
                    : ua.contains('Linux')
                        ? 'Linux'
                        : 'Computer';
    return {
      'device_name': 'SchatzPay Dashboard',
      'browser': browser,
      'os': os,
      'location': '',
    };
  }

  static Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    try {
      final res = await _sb.functions.invoke('web-login', body: body);
      final d = res.data;
      if (d is Map<String, dynamic>) return d;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map<String, dynamic>) return d;
    } catch (_) {
      return {'ok': false, 'message': 'Could not reach SchatzApp. Check your connection.'};
    }
    return {'ok': false, 'message': 'Could not sign in. Try again.'};
  }

  static Future<void> _startSession(Map<String, dynamic> r) async {
    await _sb.auth.setSession(
      r['refresh_token'] as String,
      accessToken: r['access_token'] as String?,
    );
    final id = '${r['device_id'] ?? ''}';
    if (id.isNotEmpty) web.window.localStorage.setItem(_kDevice, id);
  }

  /// New QR request. Returns (qr text, request id, poll secret, expires).
  static Future<({String qr, String id, String secret, DateTime expires})> createQr() async {
    final r = await _call({'action': 'create', ..._device(), 'keep_signed_in': true});
    if (r['ok'] != true) throw '${r['message'] ?? 'Could not create a QR code'}';
    return (
      qr: '${r['qr']}',
      id: '${r['request_id']}',
      secret: '${r['poll_secret']}',
      expires: DateTime.parse('${r['expires_at']}').toLocal(),
    );
  }

  /// pending | approved | expired | rejected | used | device_limit
  static Future<String> poll(String id, String secret) async {
    final r = await _call({'action': 'poll', 'request_id': id, 'poll_secret': secret});
    if (r['ok'] != true) return 'expired';
    final st = '${r['status']}';
    if (st == 'approved') await _startSession(r);
    return st;
  }

  static Future<void> codeLogin(String phone, String code) async {
    final r = await _call({
      'action': 'code_login',
      'phone': phone,
      'code': code,
      ..._device(),
      'keep_signed_in': true,
    });
    if (r['ok'] != true || r['refresh_token'] == null) {
      throw '${r['message'] ?? 'Could not sign in. Try again.'}';
    }
    await _startSession(r);
  }

  static Future<void> signOut() async {
    final id = web.window.localStorage.getItem(_kDevice);
    if (id != null && id.isNotEmpty) {
      try {
        await _sb.rpc('revoke_web_device', params: {'p_device_id': id});
      } catch (_) {}
    }
    web.window.localStorage.removeItem(_kDevice);
    try {
      await _sb.auth.signOut();
    } catch (_) {}
  }
}
