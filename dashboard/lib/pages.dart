import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'config.dart';
import 'data.dart';
import 'kyc.dart';
import 'support.dart';
import 'alerts.dart';
import 'ui.dart';

// ===================================================================
// ONBOARDING (no merchant yet)
// ===================================================================
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.onDone, required this.onSignOut});
  final VoidCallback onDone;
  final VoidCallback onSignOut;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  bool? _hasPlan;

  @override
  void initState() {
    super.initState();
    Repo.hasMerchantPlan().then((v) {
      if (mounted) setState(() => _hasPlan = v);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          title: const BrandMark(size: 30),
          actions: [
            TextButton.icon(
              onPressed: widget.onSignOut,
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sign out'),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: _hasPlan == null
                  ? const Padding(padding: EdgeInsets.all(60), child: CircularProgressIndicator(color: brand))
                  : _hasPlan == false
                      ? CardBox(
                          child: Column(children: [
                            const Text('👑', style: TextStyle(fontSize: 44)),
                            const SizedBox(height: 10),
                            const Text('Get the Merchant plan first',
                                style: TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            const Text(
                              'Open SchatzApp, go to Subscription Plans and choose the Merchant plan '
                              '(12, 24 or 48 months). Then come back and refresh this page.\n\n'
                              'Joining someone else\'s business? Ask the owner to add you in Team.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: soft, height: 1.5),
                            ),
                            const SizedBox(height: 18),
                            PrimaryButton('I have subscribed', () {
                              setState(() => _hasPlan = null);
                              Repo.hasMerchantPlan().then((v) {
                                if (!mounted) return;
                                setState(() => _hasPlan = v);
                                if (v) widget.onDone();
                              });
                            }, icon: Icons.refresh_rounded),
                          ]),
                        )
                      : KycWizard(onDone: widget.onDone),
            ),
          ),
        ),
      );
}

/// Business details form (register and Settings).
class BusinessForm extends StatefulWidget {
  const BusinessForm({
    super.key,
    required this.title,
    required this.sub,
    required this.button,
    required this.onSave,
    this.initial,
  });
  final String title;
  final String sub;
  final String button;
  final Future<void> Function(Map<String, String?>) onSave;
  final Map<String, dynamic>? initial;

  @override
  State<BusinessForm> createState() => _BusinessFormState();
}

class _BusinessFormState extends State<BusinessForm> {
  late final Map<String, TextEditingController> _c = {
    for (final k in ['name', 'email', 'phone', 'website', 'address', 'description', 'logo'])
      k: TextEditingController(text: '${widget.initial?[_col(k)] ?? ''}'),
  };
  String? _category;
  bool _busy = false;
  String? _error;

  static const categories = [
    'Online store', 'Food and drinks', 'Fashion', 'Electronics', 'Services', 'Education',
    'Events and tickets', 'Travel', 'Health', 'Software and hosting', 'Charity', 'Other',
  ];

  static String _col(String k) => switch (k) {
        'name' => 'business_name',
        'email' => 'business_email',
        'phone' => 'business_phone',
        'logo' => 'logo_url',
        _ => k,
      };

  @override
  void initState() {
    super.initState();
    final c = '${widget.initial?['category'] ?? ''}';
    _category = categories.contains(c) ? c : null;
  }

  Future<void> _save() async {
    if (_c['name']!.text.trim().length < 2) {
      setState(() => _error = 'Enter your business name');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave({
        for (final e in _c.entries) e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim(),
        'category': _category,
      });
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _f(String k, String label, {IconData? icon, int lines = 1, String? hint, TextInputType? type}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: _c[k],
          maxLines: lines,
          keyboardType: type,
          decoration: field(label, icon: icon, hint: hint),
        ),
      );

  @override
  Widget build(BuildContext context) => CardBox(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: const TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(widget.sub, style: const TextStyle(color: soft)),
          const SizedBox(height: 20),
          _f('name', 'Business name *', icon: Icons.storefront_rounded),
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: DropdownButtonFormField<String>(
              initialValue: _category,
              items: [for (final c in categories) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: (v) => setState(() => _category = v),
              decoration: field('Category', icon: Icons.category_rounded),
            ),
          ),
          _f('email', 'Business email', icon: Icons.email_rounded, type: TextInputType.emailAddress),
          _f('phone', 'Business phone', icon: Icons.phone_rounded, type: TextInputType.phone),
          _f('website', 'Website', icon: Icons.language_rounded, hint: 'https://'),
          _f('address', 'Business address', icon: Icons.location_on_rounded),
          _f('description', 'What do you sell?', icon: Icons.notes_rounded, lines: 3),
          _f('logo', 'Logo link (optional)', icon: Icons.image_rounded, hint: 'https://…/logo.png'),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: red)),
            const SizedBox(height: 10),
          ],
          Align(alignment: Alignment.centerRight, child: PrimaryButton(widget.button, _save, busy: _busy)),
        ]),
      );
}

// ===================================================================
// SHELL (sidebar + pages)
// ===================================================================
class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.merchant,
    required this.merchants,
    required this.onSwitch,
    required this.onSignOut,
  });
  final Merchant merchant;
  final List<Merchant> merchants;
  final ValueChanged<Merchant> onSwitch;
  final VoidCallback onSignOut;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late Merchant _m = widget.merchant;
  late int _page = _firstPage;
  final ValueNotifier<int> _tick = ValueNotifier(0);
  RealtimeChannel? _ch;
  Timer? _deb;

  // Each member only sees the pages for their roles.
  // The owner and Directors see everything.
  List<(IconData, String, bool)> get _items => [
        (Icons.space_dashboard_rounded, 'Overview', _m.isBoss),
        (Icons.receipt_long_rounded, 'Payments', _m.canSeePayments),
        (Icons.undo_rounded, 'Refunds', _m.canRefund),
        (Icons.block_rounded, 'Blocked customers', _m.canBlock),
        (Icons.code_rounded, 'Developers', _m.isBoss),
        (Icons.groups_rounded, 'Team', _m.isBoss),
        (Icons.settings_rounded, 'Settings', _m.isBoss),
        (Icons.headset_mic_rounded, 'Customer Support', _m.canSupport),
      ];

  // Menu order (Customer Support sits under Blocked customers).
  static const _order = [0, 1, 2, 3, 7, 4, 5, 6];

  int get _firstPage {
    final i = _items.indexWhere((x) => x.$3);
    return i < 0 ? 0 : i;
  }

  SupportAlerts? _alerts;

  void _alertsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    if (_m.canSupport) _alerts = SupportAlerts(_m)..addListener(_alertsChanged);
    _ch = sb
        .channel('dash-${_m.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sp_payments',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'merchant_id', value: _m.id),
          callback: (_) => _changed(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'merchants',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: _m.id),
          callback: (_) => _changed(),
        )
        .subscribe();
  }

  void _changed() {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 500), () async {
      final fresh = await Repo.reload(_m);
      if (!mounted) return;
      if (fresh != null) {
        setState(() {
          _m = fresh;
          if (!_items[_page].$3) _page = _firstPage;
        });
      }
      _tick.value++;
    });
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _deb?.cancel();
    _alerts?.removeListener(_alertsChanged);
    _alerts?.dispose();
    super.dispose();
  }

  Widget _pageBody() => ValueListenableBuilder<int>(
        valueListenable: _tick,
        builder: (_, t, _) => switch (_page) {
          0 => OverviewPage(key: ValueKey('o$t'), m: _m, onOpen: (i) => setState(() => _page = i)),
          1 => PaymentsPage(key: ValueKey('p$t'), m: _m),
          2 => RefundsPage(key: ValueKey('r$t'), m: _m),
          3 => BlockedPage(m: _m),
          4 => DevelopersPage(m: _m),
          5 => TeamPage(m: _m),
          6 => SettingsPage(m: _m, onSaved: _changed),
          _ => CustomerSupportPage(m: _m, alerts: _alerts, onSettingsSaved: _changed),
        },
      );

  Widget _nav({bool drawer = false}) => Container(
        width: 250,
        color: Colors.white,
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 22, 20, 18), child: BrandMark(size: 32)),
            if (widget.merchants.length > 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: DropdownButtonFormField<String>(
                  initialValue: _m.id,
                  isExpanded: true,
                  items: [
                    for (final x in widget.merchants)
                      DropdownMenuItem(value: x.id, child: Text(x.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (id) => widget.onSwitch(widget.merchants.firstWhere((x) => x.id == id)),
                  decoration: field('Business'),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(children: [
                  Flexible(
                    child: Text(_m.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                  if (_m.verified)
                    const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.verified_rounded, color: Color(0xFF1D9BF0), size: 18)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
              child: Text('Role: ${_m.roleLabel}',
                  style: const TextStyle(color: soft, fontSize: 12.5)),
            ),
            for (final i in _order)
              if (_items[i].$3)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  child: ListTile(
                    dense: true,
                    selected: _page == i,
                    selectedTileColor: tint,
                    selectedColor: brand,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(_items[i].$1),
                    title: Text(_items[i].$2, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
                    trailing: i == 7 && (_alerts?.count ?? 0) > 0
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(12)),
                            child: Text('${_alerts!.count}',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                          )
                        : null,
                    onTap: () {
                      setState(() => _page = i);
                      if (drawer) Navigator.pop(context);
                    },
                  ),
                ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(10),
              child: ListTile(
                leading: const Icon(Icons.logout_rounded, color: red),
                title: const Text('Sign out', style: TextStyle(color: red, fontWeight: FontWeight.w600)),
                onTap: widget.onSignOut,
              ),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final body = Column(children: [
      if (_m.status != 'approved') _statusBanner(),
      if (_m.isBoss && _m.row['kyc_submitted_at'] == null && _page != 6)
        Material(
          color: tint,
          child: InkWell(
            onTap: () => setState(() => _page = 6),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(children: [
                Icon(Icons.verified_user_rounded, color: brand),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Complete your business verification (business details, documents, owners and directors).',
                      style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
                ),
                Text('Continue →', style: TextStyle(color: brand, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      Expanded(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 24 : 16, wide ? 24 : 16, wide ? 32 : 16, wide ? 24 : 16),
          // Pages start right next to the menu.
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280), child: _pageBody()),
          ),
        ),
      ),
    ]);
    if (wide) {
      return Scaffold(
        body: Row(children: [_nav(), const VerticalDivider(width: 1, color: line), Expanded(child: body)]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text(_items[_page].$2),
      ),
      drawer: Drawer(child: _nav(drawer: true)),
      body: body,
    );
  }

  Widget _statusBanner() {
    final (bg, fg, text) = switch (_m.status) {
      'pending' => (const Color(0xFFFFF4DB), const Color(0xFF7A5200),
          'Your business is under review. You can set things up now; payments go live once approved.'),
      'suspended' => (const Color(0xFFFDECEC), red,
          'Your merchant account is suspended${_m.row['status_reason'] != null ? ': ${_m.row['status_reason']}' : ''}. Payments are paused.'),
      _ => (const Color(0xFFFDECEC), red,
          'Your application was not approved${_m.row['status_reason'] != null ? ': ${_m.row['status_reason']}' : ''}. Update your details in Settings.'),
    };
    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Text(text, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
    );
  }
}

// ===================================================================
// OVERVIEW
// ===================================================================
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key, required this.m, required this.onOpen});
  final Merchant m;
  final ValueChanged<int> onOpen;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  List<Map<String, dynamic>>? _rows;
  double _rate = 0;

  @override
  void initState() {
    super.initState();
    Repo.payments(widget.m.id, limit: 1000).then((r) {
      if (mounted) setState(() => _rows = r);
    }).catchError((_) {
      if (mounted) setState(() => _rows = []);
    });
    Repo.ngnPerSfz().then((v) {
      if (mounted) setState(() => _rate = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows ?? [];
    final now = DateTime.now();
    bool paid(Map r) => ['success', 'refunded', 'partially_refunded'].contains(r['status']);
    DateTime? at(Map r) => DateTime.tryParse('${r['paid_at'] ?? ''}')?.toLocal();
    final today = rows.where((r) => paid(r) && at(r) != null && DateUtils.isSameDay(at(r), now));
    final month = rows.where((r) => paid(r) && at(r) != null && at(r)!.year == now.year && at(r)!.month == now.month);
    num sum(Iterable<Map> l) => l.fold<num>(0, (a, r) => a + ((r['amount_ngn'] as num?) ?? 0));
    num fees(Iterable<Map> l) => l.fold<num>(0, (a, r) => a + ((r['fee_ngn'] as num?) ?? 0));
    final refunded = rows.fold<num>(0, (a, r) => a + ((r['refunded_ngn'] as num?) ?? 0));

    final wide = MediaQuery.sizeOf(context).width > 760;
    final stats = [
      _stat('Today', naira(sum(today)), '${today.length} payment${today.length == 1 ? '' : 's'}', Icons.today_rounded),
      _stat('This month', naira(sum(month)), 'Fees ${naira(fees(month))}', Icons.calendar_month_rounded),
      _stat('Successful payments', '${rows.where(paid).length}', 'All time', Icons.check_circle_rounded),
      _stat('Refunded', naira(refunded), 'All time', Icons.undo_rounded),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PageTitle('Welcome back', sub: widget.m.name),
      // Merchant Wallet
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [deep, Color(0xFF7B3FE4)]),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Merchant Wallet', style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 6),
          Text(sfz(widget.m.balance),
              style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
          if (_rate > 0)
            Text('≈ ${naira(widget.m.balance * _rate)}', style: const TextStyle(color: Colors.white70, fontSize: 15)),
          const SizedBox(height: 12),
          const Text(
            'To use this money, open SchatzApp > Wallet > Switch account > Move money to personal account.',
            style: TextStyle(color: Colors.white, fontSize: 13),
          ),
        ]),
      ),
      const SizedBox(height: 18),
      wide
          ? Row(children: [for (final s in stats) Expanded(child: Padding(padding: const EdgeInsets.only(right: 12), child: s))])
          : Wrap(spacing: 12, runSpacing: 12, children: [
              for (final s in stats) SizedBox(width: (MediaQuery.sizeOf(context).width - 44) / 2, child: s),
            ]),
      const SizedBox(height: 22),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(
                child: Text('Latest payments', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800))),
            TextButton(onPressed: () => widget.onOpen(1), child: const Text('See all')),
          ]),
          if (_rows == null)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
          else if (rows.isEmpty)
            const Empty(Icons.receipt_long_rounded, 'No payments yet',
                'Payments made with SchatzPay will show here instantly.')
          else
            for (final r in rows.take(6)) PaymentRow(r: r, m: widget.m),
        ]),
      ),
    ]);
  }

  Widget _stat(String label, String value, String sub, IconData icon) => CardBox(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: brand, size: 20),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: const TextStyle(color: soft, fontSize: 13))),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w800)),
          ),
          Text(sub, style: const TextStyle(color: soft, fontSize: 12)),
        ]),
      );
}

// ===================================================================
// PAYMENTS
// ===================================================================
class PaymentRow extends StatelessWidget {
  const PaymentRow({super.key, required this.r, required this.m, this.onChanged});
  final Map<String, dynamic> r;
  final Merchant m;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final payer = '${r['payer_name'] ?? ''}'.trim();
    return InkWell(
      onTap: () => showDialog(
        context: context,
        builder: (_) => PaymentDetails(r: r, m: m, onChanged: onChanged),
      ),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.receipt_rounded, color: brand, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(payer.isEmpty ? '${r['reference']}' : payer,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
              Text('${r['reference']} · ${when(r['paid_at'] ?? r['created_at'])}',
                  overflow: TextOverflow.ellipsis, style: const TextStyle(color: soft, fontSize: 12.5)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(naira(r['amount_ngn'] as num?), style: const TextStyle(color: ink, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            StatusChip('${r['status']}'),
          ]),
        ]),
      ),
    );
  }
}

class PaymentDetails extends StatelessWidget {
  const PaymentDetails({super.key, required this.r, required this.m, this.onChanged});
  final Map<String, dynamic> r;
  final Merchant m;
  final VoidCallback? onChanged;

  Widget _kv(BuildContext context, String k, String v, {bool copyable = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 140, child: Text(k, style: const TextStyle(color: soft))),
          Expanded(child: SelectableText(v, style: const TextStyle(color: ink, fontWeight: FontWeight.w600))),
          if (copyable && v.isNotEmpty)
            InkWell(onTap: () => copy(context, v), child: const Icon(Icons.copy_rounded, size: 16, color: soft)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final left = ((r['amount_ngn'] as num?) ?? 0) - ((r['refunded_ngn'] as num?) ?? 0);
    final canRefund = m.canRefund && ['success', 'partially_refunded'].contains(r['status']) && left > 0;
    return AlertDialog(
      title: Row(children: [
        const Expanded(child: Text('Payment')),
        StatusChip('${r['status']}'),
      ]),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _kv(context, 'Amount', naira(r['amount_ngn'] as num?)),
            _kv(context, 'SchatzPay fee', naira(r['fee_ngn'] as num?)),
            _kv(context, 'You received',
                naira(((r['amount_ngn'] as num?) ?? 0) - ((r['fee_ngn'] as num?) ?? 0))),
            if ((r['amount_sfz'] as num?) != null) _kv(context, 'Paid in Schatz', sfz(r['amount_sfz'] as num?)),
            if (((r['refunded_ngn'] as num?) ?? 0) > 0) _kv(context, 'Refunded', naira(r['refunded_ngn'] as num?)),
            _kv(context, 'Reference', '${r['reference']}', copyable: true),
            _kv(context, 'Customer', '${r['payer_name'] ?? '-'}'),
            _kv(context, 'SchatzWallet', '${r['payer_account'] ?? '-'}', copyable: true),
            _kv(context, 'Paid with', r['method'] == 'app' ? 'SchatzApp' : r['method'] == 'web' ? 'Web checkout' : '-'),
            _kv(context, 'For', '${r['description'] ?? '-'}'),
            _kv(context, 'Created', when(r['created_at'])),
            _kv(context, 'Paid', when(r['paid_at'])),
          ]),
        ),
      ),
      actions: [
        if (canRefund)
          TextButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              await showDialog(context: context, builder: (_) => RefundDialog(r: r, max: left, onDone: onChanged));
            },
            icon: const Icon(Icons.undo_rounded),
            label: const Text('Refund'),
          ),
        if (m.canBlock && r['payer_account'] != null)
          TextButton.icon(
            onPressed: () async {
              final ok = await confirm(context, 'Block this customer?',
                  '${r['payer_name'] ?? 'This customer'} will not be able to pay you with SchatzPay.',
                  ok: 'Block', danger: true);
              if (!ok || !context.mounted) return;
              try {
                await Repo.block(m.id, '${r['payer_account']}', 'Blocked from payment ${r['reference']}');
                if (context.mounted) {
                  Navigator.pop(context);
                  toast(context, 'Customer blocked');
                }
              } catch (e) {
                if (context.mounted) toast(context, errText(e), error: true);
              }
            },
            icon: const Icon(Icons.block_rounded, color: red),
            label: const Text('Block', style: TextStyle(color: red)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }
}

class RefundDialog extends StatefulWidget {
  const RefundDialog({super.key, required this.r, required this.max, this.onDone});
  final Map<String, dynamic> r;
  final num max;
  final VoidCallback? onDone;

  @override
  State<RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<RefundDialog> {
  late final _amount = TextEditingController(text: widget.max.toStringAsFixed(2));
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    final a = num.tryParse(_amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0 || a > widget.max) {
      setState(() => _error = 'Enter an amount up to ${naira(widget.max)}');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await Repo.refund('${widget.r['id']}', a, _reason.text);
      if (!mounted) return;
      if (res['success'] == true) {
        Navigator.pop(context);
        toast(context, 'Refunded ${naira(a)} to the customer\'s SchatzWallet');
        widget.onDone?.call();
      } else {
        setState(() => _error = '${res['message'] ?? 'Refund failed'}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Refund payment'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Money goes back to the customer\'s SchatzWallet from your Merchant Wallet. '
                'The SchatzPay fee is not returned.',
                style: const TextStyle(color: soft)),
            const SizedBox(height: 16),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: field('Amount (₦)', helper: 'Up to ${naira(widget.max)}', icon: Icons.payments_rounded),
            ),
            const SizedBox(height: 12),
            TextField(controller: _reason, decoration: field('Reason (optional)', icon: Icons.notes_rounded)),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: red)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          PrimaryButton('Refund', _go, busy: _busy),
        ],
      );
}

class PaymentsPage extends StatefulWidget {
  const PaymentsPage({super.key, required this.m});
  final Merchant m;

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  List<Map<String, dynamic>>? _rows;
  String _q = '';
  String _status = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Repo.payments(widget.m.id);
      if (mounted) setState(() => _rows = r);
    } catch (_) {
      if (mounted) setState(() => _rows = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final rows = (_rows ?? []).where((r) {
      if (_status != 'all') {
        if (_status == 'refunded' && !['refunded', 'partially_refunded'].contains(r['status'])) return false;
        if (_status != 'refunded' && r['status'] != _status) return false;
      }
      if (q.isEmpty) return true;
      return '${r['reference']} ${r['payer_name']} ${r['payer_account']} ${r['description']}'.toLowerCase().contains(q);
    }).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PageTitle('Payments',
          sub: 'Every payment made to your business',
          action: widget.m.status == 'approved'
              ? PrimaryButton('Create payment link', () async {
                  await showDialog(context: context, builder: (_) => PaymentLinkDialog(m: widget.m));
                  _load();
                }, icon: Icons.add_link_rounded)
              : null),
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 320,
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: field('Search', hint: 'Reference, customer, SFZ…', icon: Icons.search_rounded),
          ),
        ),
        for (final (k, label) in [
          ('all', 'All'),
          ('success', 'Successful'),
          ('pending', 'Pending'),
          ('refunded', 'Refunded'),
          ('expired', 'Expired'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _status == k,
            selectedColor: tint,
            onSelected: (_) => setState(() => _status = k),
          ),
      ]),
      const SizedBox(height: 16),
      CardBox(
        child: _rows == null
            ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
            : rows.isEmpty
                ? const Empty(Icons.receipt_long_rounded, 'No payments found', 'Try another search or filter.')
                : Column(children: [
                    for (final r in rows) PaymentRow(r: r, m: widget.m, onChanged: _load),
                  ]),
      ),
    ]);
  }
}

// ===================================================================
// REFUNDS
// ===================================================================
class RefundsPage extends StatefulWidget {
  const RefundsPage({super.key, required this.m});
  final Merchant m;

  @override
  State<RefundsPage> createState() => _RefundsPageState();
}

class _RefundsPageState extends State<RefundsPage> {
  List<Map<String, dynamic>>? _rows;

  @override
  void initState() {
    super.initState();
    Repo.refunds(widget.m.id).then((r) {
      if (mounted) setState(() => _rows = r);
    }).catchError((_) {
      if (mounted) setState(() => _rows = []);
    });
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PageTitle('Refunds',
            sub: widget.m.canRefund
                ? 'To refund, open a payment in Payments and tap Refund'
                : 'Only the owner and the Refunds role can refund'),
        CardBox(
          child: _rows == null
              ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
              : _rows!.isEmpty
                  ? const Empty(Icons.undo_rounded, 'No refunds yet', 'Refunds you make will show here.')
                  : Column(children: [
                      for (final r in _rows!)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(backgroundColor: tint, child: Icon(Icons.undo_rounded, color: brand)),
                          title: Text(naira(r['amount_ngn'] as num?), style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(
                              'Payment ${(r['sp_payments'] as Map?)?['reference'] ?? ''} · ${when(r['created_at'])}'
                              '${(r['reason'] ?? '').toString().isNotEmpty ? '\n${r['reason']}' : ''}'),
                          trailing: Text(sfz(r['amount_sfz'] as num?), style: const TextStyle(color: soft)),
                        ),
                    ]),
        ),
      ]);
}

// ===================================================================
// BLOCKED CUSTOMERS
// ===================================================================
class BlockedPage extends StatefulWidget {
  const BlockedPage({super.key, required this.m});
  final Merchant m;

  @override
  State<BlockedPage> createState() => _BlockedPageState();
}

class _BlockedPageState extends State<BlockedPage> {
  List<Map<String, dynamic>>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Repo.blocked(widget.m.id);
      if (mounted) setState(() => _rows = r);
    } catch (_) {
      if (mounted) setState(() => _rows = []);
    }
  }

  Future<void> _add() async {
    final acc = TextEditingController();
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Block a customer'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: acc,
              textCapitalization: TextCapitalization.characters,
              decoration: field('Customer\'s SchatzWallet account', hint: 'SFZ…', icon: Icons.person_rounded),
            ),
            const SizedBox(height: 12),
            TextField(controller: reason, decoration: field('Reason (optional)', icon: Icons.notes_rounded)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: red),
            child: const Text('Block'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Repo.block(widget.m.id, acc.text, reason.text);
      if (mounted) toast(context, 'Customer blocked');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PageTitle('Blocked customers',
            sub: 'Blocked customers cannot pay you with SchatzPay',
            action: widget.m.canBlock ? PrimaryButton('Block customer', _add, icon: Icons.block_rounded) : null),
        CardBox(
          child: _rows == null
              ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
              : _rows!.isEmpty
                  ? const Empty(Icons.verified_user_rounded, 'Nobody is blocked', 'Block a customer to stop them paying you.')
                  : Column(children: [
                      for (final r in _rows!)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFDECEC), child: Icon(Icons.block_rounded, color: red)),
                          title: Text('${r['name'] ?? 'SchatzApp user'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${r['account_number'] ?? ''} · ${when(r['created_at'])}'
                              '${(r['reason'] ?? '').toString().isNotEmpty ? '\n${r['reason']}' : ''}'),
                          trailing: widget.m.canBlock
                              ? TextButton(
                                  onPressed: () async {
                                    try {
                                      await Repo.unblock(widget.m.id, '${r['user_id']}');
                                      if (mounted) toast(context, 'Unblocked');
                                      _load();
                                    } catch (e) {
                                      if (mounted) toast(context, errText(e), error: true);
                                    }
                                  },
                                  child: const Text('Unblock'),
                                )
                              : null,
                        ),
                    ]),
        ),
      ]);
}

// ===================================================================
// DEVELOPERS (owner)
// ===================================================================
class DevelopersPage extends StatefulWidget {
  const DevelopersPage({super.key, required this.m});
  final Merchant m;

  @override
  State<DevelopersPage> createState() => _DevelopersPageState();
}

class _DevelopersPageState extends State<DevelopersPage> {
  List<Map<String, dynamic>> _keys = [];
  Map<String, dynamic>? _hook;
  final _url = TextEditingController();
  bool _showSecret = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final k = await Repo.apiKeys(widget.m.id);
      final h = await Repo.webhook(widget.m.id);
      if (!mounted) return;
      setState(() {
        _keys = k;
        _hook = h;
        _url.text = '${h?['url'] ?? ''}';
      });
    } catch (_) {}
  }

  Future<void> _newKeys() async {
    if (_keys.any((k) => k['revoked_at'] == null)) {
      final ok = await confirm(context, 'Create new keys?',
          'Your current secret key will stop working at once. Update your website with the new key.',
          ok: 'Create new keys', danger: true);
      if (!ok) return;
    }
    try {
      final r = await Repo.newKeys(widget.m.id);
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Your new API keys'),
          content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF4DB), borderRadius: BorderRadius.circular(10)),
                child: const Text(
                  'Copy the secret key now. It will not be shown again. Keep it on your server only: never in a website, app or chat.',
                  style: TextStyle(color: Color(0xFF7A5200)),
                ),
              ),
              const SizedBox(height: 14),
              _keyBox(c, 'Public key', '${r['public_key']}'),
              const SizedBox(height: 10),
              _keyBox(c, 'Secret key', '${r['secret_key']}'),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('I have copied it'))],
        ),
      );
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Widget _keyBox(BuildContext c, String label, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: soft, fontSize: 12.5)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Expanded(child: SelectableText(v, style: const TextStyle(fontFamily: 'monospace', fontSize: 13))),
            IconButton(onPressed: () => copy(c, v, '$label copied'), icon: const Icon(Icons.copy_rounded, size: 18)),
          ]),
        ),
      ]);

  Future<void> _saveHook() async {
    setState(() => _busy = true);
    try {
      await Repo.setWebhook(widget.m.id, _url.text);
      if (mounted) toast(context, 'Webhook saved');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() async {
    try {
      final r = await Repo.testWebhook(widget.m.id);
      if (!mounted) return;
      toast(context,
          r['sent'] == true ? 'Test sent. Your server answered ${r['status']}.' : '${r['reason'] ?? r['message'] ?? 'Test failed'}',
          error: r['sent'] != true);
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _keys.where((k) => k['revoked_at'] == null).toList();
    final secret = '${_hook?['signing_secret'] ?? ''}';
    const base = '$supabaseUrl/functions/v1/schatzpay';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageTitle('Developers', sub: 'Connect your website or app to SchatzPay'),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('API keys', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800))),
            PrimaryButton(active.isEmpty ? 'Create keys' : 'Create new keys', _newKeys, icon: Icons.key_rounded),
          ]),
          const SizedBox(height: 12),
          if (active.isEmpty)
            const Text('No keys yet. Create keys to accept payments from your website.', style: TextStyle(color: soft))
          else ...[
            _keyBox(context, 'Public key', '${active.first['public_key']}'),
            const SizedBox(height: 10),
            Text('Secret key: sk_live_••••••••${active.first['secret_last4']}  ·  created ${when(active.first['created_at'])}',
                style: const TextStyle(color: soft)),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Webhook', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('We POST charge.success and refund.processed events to this address.', style: TextStyle(color: soft)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: TextField(controller: _url, decoration: field('Webhook URL', hint: 'https://yourshop.com/schatzpay-webhook', icon: Icons.link_rounded))),
            const SizedBox(width: 10),
            PrimaryButton('Save', _saveHook, busy: _busy),
          ]),
          if (secret.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(children: [
              const Text('Signing secret: ', style: TextStyle(color: soft)),
              Expanded(
                child: SelectableText(_showSecret ? secret : 'whsec_••••••••••••',
                    style: const TextStyle(fontFamily: 'monospace')),
              ),
              IconButton(
                onPressed: () => setState(() => _showSecret = !_showSecret),
                icon: Icon(_showSecret ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
              ),
              IconButton(onPressed: () => copy(context, secret, 'Secret copied'), icon: const Icon(Icons.copy_rounded, size: 18)),
            ]),
            const Text('Check the x-schatzpay-signature header: HMAC-SHA512 of the raw body with this secret.',
                style: TextStyle(color: soft, fontSize: 12.5)),
          ],
          const SizedBox(height: 10),
          TextButton.icon(onPressed: _test, icon: const Icon(Icons.send_rounded), label: const Text('Send a test event')),
        ]),
      ),
      const SizedBox(height: 16),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Quick start', style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          _code(context, '1. Create a payment (from your server)',
              'POST $base/initialize\nAuthorization: Bearer sk_live_…\n\n{ "amount": 12500, "reference": "ORDER-1001",\n  "description": "Domain", "callback_url": "https://yourshop.com/paid" }'),
          _code(context, '2. Send the customer to data.checkout_url', 'They pay with SchatzWallet and come back to your callback_url.'),
          _code(context, '3. Always check the payment before giving value', 'GET $base/verify/ORDER-1001\nAuthorization: Bearer sk_live_…'),
          _code(context, 'Refund', 'POST $base/refund\n{ "reference": "ORDER-1001", "amount": 5000 }'),
          const SizedBox(height: 6),
          const Text('Fees: under ₦10,000 → ₦40. ₦10,000 and above → ₦100. Paid by you, taken from each payment.',
              style: TextStyle(color: soft)),
        ]),
      ),
    ]);
  }

  Widget _code(BuildContext context, String title, String code) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFF16112B), borderRadius: BorderRadius.circular(10)),
            child: SelectableText(code,
                style: const TextStyle(color: Color(0xFFE7E1FF), fontFamily: 'monospace', fontSize: 12.5, height: 1.45)),
          ),
        ]),
      );
}

// ===================================================================
// TEAM (owner)
// ===================================================================
class TeamPage extends StatefulWidget {
  const TeamPage({super.key, required this.m});
  final Merchant m;

  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  List<Map<String, dynamic>>? _rows;

  static const roles = {
    'director': ('Director', 'Full access to everything. Only the owner can move money out.'),
    'refunds': ('Refunds', 'Payments and Refunds pages; can refund payments'),
    'blocking': ('Blocking', 'Blocked customers page; can block and unblock customers'),
    'support': ('Customer support', 'Customer Support page and payments. Needs the Merchant plan and a verified wallet.'),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Repo.team(widget.m.id);
      if (mounted) setState(() => _rows = r);
    } catch (_) {
      if (mounted) setState(() => _rows = []);
    }
  }

  /// Add a member, or change an existing member's roles.
  Future<void> _edit({Map<String, dynamic>? member}) async {
    final acc = TextEditingController(text: '${member?['account_number'] ?? ''}');
    final chosen = <String>{
      for (final r in (member?['roles'] as List?) ?? const []) '$r',
    }..remove('owner');
    if (chosen.isEmpty) chosen.add('support');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(member == null ? 'Add team member' : 'Change roles'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (member == null) ...[
                const Text('They sign in to this dashboard with their own SchatzApp.', style: TextStyle(color: soft)),
                const SizedBox(height: 14),
                TextField(
                  controller: acc,
                  textCapitalization: TextCapitalization.characters,
                  decoration: field('Their SchatzWallet account', hint: 'SFZ…', icon: Icons.person_add_rounded),
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${member['name']}  ·  ${member['account_number'] ?? ''}',
                      style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
                ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Choose one or more roles', style: TextStyle(color: soft, fontSize: 12.5)),
              ),
              for (final e in roles.entries)
                CheckboxListTile(
                  value: chosen.contains(e.key),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => set(() {
                    if (v == true) {
                      if (e.key == 'director') {
                        chosen
                          ..clear()
                          ..add('director');
                      } else {
                        chosen
                          ..remove('director')
                          ..add(e.key);
                      }
                    } else {
                      chosen.remove(e.key);
                    }
                  }),
                  title: Text(e.value.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(e.value.$2),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text(member == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await Repo.setMember(widget.m.id, acc.text, chosen.toList());
      if (mounted) toast(context, member == null ? 'Team member added' : 'Roles updated');
      _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _add() => _edit();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PageTitle('Team',
            sub: 'Give each member one or more roles. A Director can do everything.',
            action: PrimaryButton('Add member', _add, icon: Icons.person_add_rounded)),
        CardBox(
          child: _rows == null
              ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
              : Column(children: [
                  for (final r in _rows!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: tint,
                        child: Text(('${r['name'] ?? '?'}').characters.first.toUpperCase(),
                            style: const TextStyle(color: brand, fontWeight: FontWeight.w800)),
                      ),
                      title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${r['account_number'] ?? ''}'),
                      trailing: ((r['roles'] as List?) ?? [r['role']]).contains('owner')
                          ? const Chip(label: Text('Owner'))
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(
                                child: Wrap(spacing: 4, runSpacing: 4, children: [
                                  for (final x in ((r['roles'] as List?) ?? [r['role']]))
                                    Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(roles['$x']?.$1 ?? '$x'),
                                    ),
                                ]),
                              ),
                              IconButton(
                                tooltip: 'Change roles',
                                icon: const Icon(Icons.edit_rounded, color: brand),
                                onPressed: () => _edit(member: r),
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(Icons.person_remove_rounded, color: red),
                                onPressed: () async {
                                  final ok = await confirm(context, 'Remove ${r['name']}?',
                                      'They will lose access to this dashboard.', ok: 'Remove', danger: true);
                                  if (!ok) return;
                                  try {
                                    await Repo.removeMember(widget.m.id, '${r['user_id']}');
                                    _load();
                                  } catch (e) {
                                    if (mounted) toast(context, errText(e), error: true);
                                  }
                                },
                              ),
                            ]),
                    ),
                ]),
        ),
      ]);
}

// ===================================================================
// SETTINGS (owner)
// ===================================================================
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.m, required this.onSaved});
  final Merchant m;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final submitted = DateTime.tryParse('${m.row['kyc_submitted_at'] ?? ''}')?.toLocal();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PageTitle('Settings',
          sub: submitted == null
              ? 'Complete your business verification below'
              : 'Verification submitted ${DateFormat('d MMM yyyy').format(submitted)}. Update anything and submit again.'),
      KycWizard(
        merchant: m,
        onDone: () {
          onSaved();
          toast(context, 'Saved and submitted for review');
        },
      ),
      const SizedBox(height: 14),
      Text('Changing your business name sends it back for review and removes the verified badge. '
          'Status: ${m.status}.', style: const TextStyle(color: soft, fontSize: 12.5)),
    ]);
  }
}

// ===================================================================
// PAYMENT LINK (no API key needed)
// ===================================================================
class PaymentLinkDialog extends StatefulWidget {
  const PaymentLinkDialog({super.key, required this.m});
  final Merchant m;

  @override
  State<PaymentLinkDialog> createState() => _PaymentLinkDialogState();
}

class _PaymentLinkDialogState extends State<PaymentLinkDialog> {
  final _amount = TextEditingController();
  final _desc = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _link;
  String? _ref;

  Future<void> _create() async {
    final a = num.tryParse(_amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await Repo.createLink(widget.m.id, a, _desc.text);
      if (!mounted) return;
      if (r['success'] == true) {
        setState(() {
          _link = '${r['checkout_url']}';
          _ref = '${r['reference']}';
        });
      } else {
        setState(() => _error = '${r['message'] ?? 'Could not create the link'}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_link == null ? 'Create payment link' : 'Payment link ready'),
        content: SizedBox(
          width: 460,
          child: _link == null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Send this link to a customer. They pay with SchatzWallet and the money lands in your Merchant Wallet.',
                      style: TextStyle(color: soft)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _amount,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    decoration: field('Amount (₦)', icon: Icons.payments_rounded),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: _desc, decoration: field('What is it for? (optional)', icon: Icons.notes_rounded)),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: red)),
                  ],
                ])
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Reference: $_ref', style: const TextStyle(color: soft)),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
                    child: SelectableText(_link!, style: const TextStyle(color: deep)),
                  ),
                  const SizedBox(height: 8),
                  const Text('The link works for 30 minutes and can be paid once.', style: TextStyle(color: soft, fontSize: 12.5)),
                ]),
        ),
        actions: _link == null
            ? [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                PrimaryButton('Create link', _create, busy: _busy),
              ]
            : [
                TextButton.icon(
                  onPressed: () => copy(context, _link!, 'Link copied'),
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copy'),
                ),
                PrimaryButton('Open', () => web.window.open(_link!, '_blank'), icon: Icons.open_in_new_rounded),
              ],
      );
}
