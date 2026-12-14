import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

SupabaseClient get sb => Supabase.instance.client;
String get myId => sb.auth.currentUser?.id ?? '';

String naira(num? v) => '₦${NumberFormat('#,##0.00').format(v ?? 0)}';
String sfz(num? v) => '${NumberFormat('#,##0.##').format(v ?? 0)} SFZ';
String when(dynamic t) {
  final d = DateTime.tryParse('${t ?? ''}')?.toLocal();
  return d == null ? '' : DateFormat('d MMM yyyy, h:mm a').format(d);
}

/// Readable text from any server error.
String errText(Object e) {
  if (e is PostgrestException) return e.message;
  if (e is FunctionException) {
    final d = e.details;
    if (d is Map && d['message'] != null) return '${d['message']}';
  }
  if (e is String) return e;
  return 'Something went wrong. Please try again.';
}

class Merchant {
  Merchant(this.row, this.roles);
  final Map<String, dynamic> row;
  final List<String> roles; // owner | director | refunds | blocking | support

  String get id => '${row['id']}';
  String get name => '${row['business_name'] ?? ''}';
  String get status => '${row['status'] ?? 'pending'}';
  bool get verified => row['verified'] == true;
  num get balance => (row['balance_sfz'] as num?) ?? 0;

  /// The real owner (only they can move money out).
  bool get isOwner => roles.contains('owner');

  /// Owner or Director: full access.
  bool get isBoss => isOwner || roles.contains('director');
  bool get canRefund => isBoss || roles.contains('refunds');
  bool get canBlock => isBoss || roles.contains('blocking');
  bool get canSupport => isBoss || roles.contains('support');
  bool get canSeePayments => isBoss || roles.contains('refunds') || roles.contains('support');

  String get roleLabel {
    if (isOwner) return 'Owner';
    if (roles.contains('director')) return 'Director';
    return roles.map((r) => roleNames[r] ?? r).join(', ');
  }

  static const roleNames = {
    'owner': 'Owner',
    'director': 'Director',
    'refunds': 'Refunds',
    'blocking': 'Blocking',
    'support': 'Customer support',
  };
}

List<String> _rolesOf(Map r) {
  final list = r['roles'];
  if (list is List && list.isNotEmpty) return [for (final x in list) '$x'];
  return ['${r['role'] ?? 'support'}'];
}

class Repo {
  /// Every merchant I belong to (owner first).
  static Future<List<Merchant>> myMerchants() async {
    final mem = await sb.from('merchant_members').select('merchant_id, role, roles').eq('user_id', myId);
    final roles = {for (final r in mem as List) '${r['merchant_id']}': _rolesOf(r)};
    if (roles.isEmpty) return [];
    final rows = await sb.from('merchants').select().inFilter('id', roles.keys.toList());
    final list = <Merchant>[
      for (final r in rows as List) Merchant(Map<String, dynamic>.from(r), roles['${r['id']}'] ?? const ['support']),
    ];
    list.sort((a, b) => (a.isOwner ? 0 : 1).compareTo(b.isOwner ? 0 : 1));
    return list;
  }

  static Future<Merchant?> reload(Merchant m) async {
    final r = await sb.from('merchants').select().eq('id', m.id).maybeSingle();
    if (r == null) return null;
    List<String> roles = m.roles;
    try {
      final x = await sb.rpc('sp_my_roles', params: {'p_merchant': m.id});
      if (x is List && x.isNotEmpty) roles = [for (final e in x) '$e'];
    } catch (_) {}
    return Merchant(Map<String, dynamic>.from(r), roles);
  }

  static Future<bool> hasMerchantPlan() async {
    try {
      final r = await sb
          .from('user_subscriptions')
          .select('expires_at')
          .eq('user_id', myId)
          .eq('plan_id', 'merchant')
          .maybeSingle();
      final t = DateTime.tryParse('${r?['expires_at'] ?? ''}');
      return t != null && t.isAfter(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> myProfile() async {
    try {
      return await sb
          .from('profiles')
          .select('full_name, username, avatar_url')
          .eq('id', myId)
          .maybeSingle();
    } catch (_) {
      return null;
    }
  }

  static Future<String> register(Map<String, String?> f) async {
    final id = await sb.rpc('sp_register_merchant', params: {
      'p_business_name': f['name'],
      'p_email': f['email'],
      'p_phone': f['phone'],
      'p_website': f['website'],
      'p_category': f['category'],
      'p_address': f['address'],
      'p_description': f['description'],
      'p_logo_url': f['logo'],
    });
    return '$id';
  }

  static Future<void> update(String merchantId, Map<String, String?> f) => sb.rpc('sp_update_merchant', params: {
        'p_merchant': merchantId,
        'p_business_name': f['name'],
        'p_email': f['email'],
        'p_phone': f['phone'],
        'p_website': f['website'],
        'p_category': f['category'],
        'p_address': f['address'],
        'p_description': f['description'],
        'p_logo_url': f['logo'],
      });

  static Future<List<Map<String, dynamic>>> payments(String merchantId, {int limit = 500}) async {
    final r = await sb.rpc('sp_payment_list', params: {'p_merchant': merchantId, 'p_limit': limit});
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<List<Map<String, dynamic>>> refunds(String merchantId) async {
    final r = await sb
        .from('sp_refunds')
        .select('*, sp_payments(reference)')
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false)
        .limit(500);
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<List<Map<String, dynamic>>> ledger(String merchantId) async {
    final r = await sb
        .from('merchant_ledger')
        .select()
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false)
        .limit(200);
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<List<Map<String, dynamic>>> blocked(String merchantId) async {
    final r = await sb.rpc('sp_blocked_list', params: {'p_merchant': merchantId});
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<void> block(String merchantId, String account, String reason) =>
      sb.rpc('sp_block_customer', params: {
        'p_merchant': merchantId,
        'p_account': account.trim().toUpperCase(),
        'p_reason': reason.trim().isEmpty ? null : reason.trim(),
      });

  static Future<void> unblock(String merchantId, String userId) =>
      sb.rpc('sp_unblock_customer', params: {'p_merchant': merchantId, 'p_user': userId});

  static Future<List<Map<String, dynamic>>> team(String merchantId) async {
    final r = await sb.rpc('sp_team', params: {'p_merchant': merchantId});
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<void> setMember(String merchantId, String account, List<String> roles) =>
      sb.rpc('sp_set_member_roles', params: {
        'p_merchant': merchantId,
        'p_account': account.trim().toUpperCase(),
        'p_roles': roles,
      });

  static Future<void> removeMember(String merchantId, String userId) =>
      sb.rpc('sp_remove_member', params: {'p_merchant': merchantId, 'p_user': userId});

  static Future<List<Map<String, dynamic>>> apiKeys(String merchantId) async {
    final r = await sb
        .from('merchant_api_keys')
        .select('id, public_key, secret_last4, created_at, revoked_at')
        .eq('merchant_id', merchantId)
        .order('created_at', ascending: false);
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<Map<String, dynamic>> newKeys(String merchantId) async {
    final r = await sb.rpc('sp_create_api_keys', params: {'p_merchant': merchantId});
    return Map<String, dynamic>.from(r as Map);
  }

  static Future<Map<String, dynamic>?> webhook(String merchantId) async =>
      await sb.from('merchant_webhooks').select().eq('merchant_id', merchantId).maybeSingle();

  static Future<void> setWebhook(String merchantId, String url) =>
      sb.rpc('sp_set_webhook', params: {'p_merchant': merchantId, 'p_url': url.trim()});

  static Future<Map<String, dynamic>> _edge(String path, Map body) async {
    final res = await sb.functions.invoke('schatzpay/$path', body: body);
    final d = res.data;
    return d is Map<String, dynamic> ? d : {'success': false};
  }

  static Future<Map<String, dynamic>> refund(String paymentId, num amount, String reason) =>
      _edge('dashboard/refund', {
        'payment_id': paymentId,
        'amount': amount,
        'reason': reason.trim().isEmpty ? null : reason.trim(),
      });

  static Future<Map<String, dynamic>> createLink(String merchantId, num amount, String description) =>
      _edge('dashboard/create-link', {
        'merchant_id': merchantId,
        'amount': amount,
        'description': description.trim().isEmpty ? null : description.trim(),
      });

  static Future<Map<String, dynamic>> testWebhook(String merchantId) =>
      _edge('dashboard/test-webhook', {'merchant_id': merchantId});

  /// NGN for 1 SFZ (live rate), or 0 if unknown.
  static Future<double> ngnPerSfz() async {
    try {
      final r = await http.get(
        Uri.parse('$supabaseUrl/functions/v1/fx-rate?from=EUR&to=NGN'),
        headers: {'apikey': supabaseAnonKey, 'Authorization': 'Bearer $supabaseAnonKey'},
      );
      final d = jsonDecode(r.body);
      final rate = (d is Map ? d['rate'] : null);
      final v = rate is num ? rate.toDouble() : double.tryParse('$rate') ?? 0;
      return v / 100; // 1 EUR = 100 SFZ
    } catch (_) {
      return 0;
    }
  }
}
