import 'dart:typed_data';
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
  // Uploads: show the real reason, not "Something went wrong".
  if (e is StorageException) return 'Upload failed: ${e.message}';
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

  /// Country the business registered in, and its currency.
  String get country => '${row['country_of_registration'] ?? ''}';
  String get localCurrency => currencyOfCountry(country);

  /// The real owner (only they can move money out directly).
  bool get isOwner => roles.contains('owner');

  /// Owner, Director or Manager: full access to the dashboard.
  bool get isBoss => isOwner || roles.contains('director') || roles.contains('manager');

  /// Owner or Director: can see the balance (Managers see •••).
  bool get canSeeBalance => isOwner || roles.contains('director');
  bool get canRefund => isBoss || roles.contains('refunds');
  bool get canBlock => isBoss || roles.contains('blocking');
  bool get canSupport => isBoss || roles.contains('support');
  bool get canSeePayments => isBoss || roles.contains('refunds') || roles.contains('support');

  String get roleLabel {
    if (isOwner) return 'Owner';
    if (roles.contains('director')) return 'Director';
    if (roles.contains('manager')) return 'Manager';
    return roles.map((r) => roleNames[r] ?? r).join(', ');
  }

  static const roleNames = {
    'owner': 'Owner',
    'director': 'Director',
    'manager': 'Manager',
    'refunds': 'Refunds',
    'blocking': 'Blocking',
    'support': 'Customer support',
  };
}

/// Content type for an uploaded file, from its extension.
String mimeOf(String? extension) => switch ((extension ?? '').toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'pdf' => 'application/pdf',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls' => 'application/vnd.ms-excel',
      'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'txt' => 'text/plain',
      'zip' => 'application/zip',
      _ => 'application/octet-stream',
    };

/// Up to 6 businesses can be owned by one SchatzApp account.
const maxOwnedBusinesses = 6;
bool canCreateBusiness(List<Merchant> all) =>
    all.where((m) => m.isOwner).length < maxOwnedBusinesses;

List<String> _rolesOf(Map r) {
  final list = r['roles'];
  if (list is List && list.isNotEmpty) return [for (final x in list) '$x'];
  return ['${r['role'] ?? 'support'}'];
}

class Repo {
  /// Every merchant I belong to (owner first). The balance only comes back
  /// for the owner and Directors.
  static Future<List<Merchant>> myMerchants() async {
    final rows = await sb.rpc('sp_my_merchant_rows');
    final list = <Merchant>[
      for (final r in rows as List)
        Merchant(Map<String, dynamic>.from(r as Map), _rolesOf({'roles': r['my_roles']})),
    ];
    list.sort((a, b) => (a.isOwner ? 0 : 1).compareTo(b.isOwner ? 0 : 1));
    return list;
  }

  static Future<Merchant?> reload(Merchant m) async {
    final all = await myMerchants();
    for (final x in all) {
      if (x.id == m.id) return x;
    }
    return null;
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

  /// Unread replies from SchatzPay (Contact SchatzPay badge).
  static Future<int> inboxUnread(String merchantId) async {
    try {
      final r = await sb.rpc('sp_inbox_unread', params: {'p_merchant': merchantId});
      return (r as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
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
        .select('*, sp_payments(reference, sp_reference)')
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

  static Future<Map<String, dynamic>> createLink(String merchantId, num amount, String description,
          {String currency = 'NGN', String? accountId}) =>
      _edge('dashboard/create-link', {
        'merchant_id': merchantId,
        'amount': amount,
        'currency': currency,
        if (accountId != null) 'account_id': accountId,
        'description': description.trim().isEmpty ? null : description.trim(),
      });

  static Future<Map<String, dynamic>> testWebhook(String merchantId) =>
      _edge('dashboard/test-webhook', {'merchant_id': merchantId});

  /// NGN for 1 SFZ (live rate), or 0 if unknown.
  /// Units of [cur] for 1 SFZ (1 EUR = 100 SFZ). 0 if unavailable.
  static final Map<String, double> _perSfz = {};
  static Future<double> perSfz(String cur) async {
    cur = cur.toUpperCase();
    if (cur == 'SFZ') return 1;
    if (_perSfz[cur] != null) return _perSfz[cur]!;
    try {
      final r = await http.get(
        Uri.parse('$supabaseUrl/functions/v1/fx-rate?from=EUR&to=$cur'),
        headers: {'apikey': supabaseAnonKey, 'Authorization': 'Bearer $supabaseAnonKey'},
      );
      final d = jsonDecode(r.body);
      final rate = (d is Map ? d['rate'] : null);
      final v = rate is num ? rate.toDouble() : double.tryParse('$rate') ?? 0;
      if (v > 0) return _perSfz[cur] = v / 100;
    } catch (_) {}
    return 0;
  }

  /// Uploads a logo (PNG/JPG/JPEG) and returns its public address.
  static Future<String> uploadLogo(String folder, Uint8List bytes, String ext) async {
    final path = '$folder/logo-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await sb.storage.from('merchant-logos').uploadBinary(path, bytes,
        fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg', upsert: true));
    return sb.storage.from('merchant-logos').getPublicUrl(path);
  }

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


/// Amount in the currency the payment was priced in (₦, €, \$, £ ...).
String money(num? v, String? currency) {
  const symbols = {
    'NGN': '₦', 'EUR': '€', 'USD': '\$', 'GBP': '£', 'GHS': 'GH₵', 'KES': 'KSh ',
    'ZAR': 'R ', 'CAD': 'CA\$', 'AUD': 'A\$', 'JPY': '¥', 'CNY': 'CN¥', 'INR': '₹',
  };
  final cur = (currency ?? 'NGN').toUpperCase();
  if (cur == 'NGN') return naira(v);
  final f = NumberFormat('#,##0.00').format(v ?? 0);
  final sym = symbols[cur];
  return sym != null ? '$sym$f' : '$cur $f';
}

/// A payment's price as the merchant set it.
String priceOf(Map r) => money((r['amount'] as num?) ?? (r['amount_ngn'] as num?), '${r['currency'] ?? 'NGN'}');

const currencies = ['NGN', 'EUR', 'USD', 'GBP', 'GHS', 'KES', 'ZAR', 'CAD', 'AUD', 'UGX', 'TZS', 'RWF', 'XAF', 'XOF', 'EGP', 'AED', 'INR'];


/// Main currency for a country name (as picked during verification).
String currencyOfCountry(String country) {
  const map = {
    'nigeria': 'NGN', 'ghana': 'GHS', 'kenya': 'KES', 'south africa': 'ZAR', 'united kingdom': 'GBP',
    'united states': 'USD', 'united states of america': 'USD', 'usa': 'USD', 'canada': 'CAD',
    'australia': 'AUD', 'germany': 'EUR', 'france': 'EUR', 'netherlands': 'EUR', 'ireland': 'EUR',
    'italy': 'EUR', 'spain': 'EUR', 'belgium': 'EUR', 'austria': 'EUR', 'portugal': 'EUR',
    'finland': 'EUR', 'greece': 'EUR', 'uganda': 'UGX', 'tanzania': 'TZS', 'rwanda': 'RWF',
    'cameroon': 'XAF', 'senegal': 'XOF', 'ivory coast': 'XOF', "côte d'ivoire": 'XOF', 'benin': 'XOF',
    'togo': 'XOF', 'egypt': 'EGP', 'morocco': 'MAD', 'india': 'INR', 'china': 'CNY', 'japan': 'JPY',
    'united arab emirates': 'AED', 'saudi arabia': 'SAR', 'switzerland': 'CHF', 'sweden': 'SEK',
    'norway': 'NOK', 'denmark': 'DKK', 'poland': 'PLN', 'brazil': 'BRL', 'mexico': 'MXN',
  };
  return map[country.trim().toLowerCase()] ?? '';
}
