import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'config.dart';
import 'data.dart';
import 'ui.dart';

/// SchatzAuth: send verification codes to SchatzApp users.
/// Tabs: Dashboard, Plans, Monthly records, Developer API.
class SchatzAuthPage extends StatefulWidget {
  const SchatzAuthPage({super.key, required this.m});
  final Merchant m;

  @override
  State<SchatzAuthPage> createState() => _SchatzAuthPageState();
}

class _SchatzAuthPageState extends State<SchatzAuthPage> {
  int _tab = 0;
  Map<String, dynamic>? _d;
  String? _error;
  bool _busy = false;
  double _ngnPerSfz = 0; // NGN for 1 SFZ

  /// A ₦ price shown in Schatz (what the Merchant Wallet pays).
  String _inSfz(dynamic ngn) {
    final v = (ngn as num?) ?? 0;
    if (_ngnPerSfz <= 0) return '… SFZ';
    return sfz((v / _ngnPerSfz * 100).roundToDouble() / 100);
  }

  /// The same price in euros, shown to every merchant (1 SFZ = €0.01).
  String _inEur(dynamic ngn) {
    final v = (ngn as num?) ?? 0;
    if (_ngnPerSfz <= 0) return '€…';
    // Same rounding as the SFZ price, so 300 SFZ shows as €3 (no decimals).
    final sfz = (v / _ngnPerSfz * 100).roundToDouble() / 100;
    final eur = sfz / 100;
    final whole = (eur - eur.roundToDouble()).abs() < 0.005;
    return '€${NumberFormat(whole ? '#,##0' : '#,##0.00').format(whole ? eur.roundToDouble() : eur)}';
  }

  static const _tabs = ['Dashboard', 'Plans', 'Monthly records', 'Developer API'];

  @override
  void initState() {
    super.initState();
    _load();
    Repo.perSfz('NGN').then((v) {
      if (mounted) setState(() => _ngnPerSfz = v);
    });
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sa_dashboard', params: {'p_merchant': widget.m.id});
      if (mounted) setState(() => _d = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  bool get _active => _d?['active'] == true;
  bool get _canManage => _d?['can_manage'] == true;
  int _n(String k) => (_d?[k] as num?)?.toInt() ?? 0;

  Future<void> _buy(String kind, {Map<String, dynamic>? plan}) async {
    final extra = Map<String, dynamic>.from(_d?['extra'] as Map? ?? {});
    final title = kind == 'plan' ? 'Buy ${plan!['name']} plan?' : 'Buy extra credits?';
    final body = kind == 'plan'
        ? '${NumberFormat('#,##0').format(plan!['credits'])} credits for this month for ${_inSfz(plan['price_ngn'])} (≈ ${_inEur(plan['price_ngn'])}), '
            'paid in Schatz from your Merchant Wallet at today\'s rate. Monthly credits expire at the end of the month.'
        : '${extra['credits']} extra credits for ${_inSfz(extra['price_ngn'])} (≈ ${_inEur(extra['price_ngn'])}), paid in Schatz from your Merchant Wallet. '
            'Extra credits never expire and are used after your monthly credits.';
    final ok = await confirm(context, title, body, ok: 'Buy');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await sb.functions.invoke('schatzpay/schatzauth/buy', body: {
        'merchant_id': widget.m.id,
        'kind': kind,
        if (plan != null) 'plan_id': plan['id'],
      });
      final d = res.data is Map ? res.data as Map : {};
      if (mounted) toast(context, 'Done. ${d['credits'] ?? ''} credits added (${sfz(d['amount_sfz'] as num?)}).');
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _autoRenew(bool on) async {
    setState(() => _busy = true);
    try {
      await sb.rpc('sa_set_auto_renew', params: {'p_merchant': widget.m.id, 'p_on': on});
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The dashboard shell already scrolls and pads each page, so this is a
    // plain Column (a ListView here had no height and drew a blank page).
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PageTitle('SchatzAuth', sub: 'Send verification codes to your customers inside SchatzApp.'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < _tabs.length; i++)
          ChoiceChip(
            label: Text(_tabs[i]),
            selected: _tab == i,
            selectedColor: tint,
            labelStyle: TextStyle(color: _tab == i ? brand : ink, fontWeight: FontWeight.w600),
            onSelected: (_) => setState(() => _tab = i),
          ),
      ]),
      const SizedBox(height: 18),
      if (_d == null && _error == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: brand)))
      else if (_d == null)
        Text(_error!, style: const TextStyle(color: red))
      else
        switch (_tab) {
          0 => _dashboard(),
          1 => _plans(),
          2 => _SaRecords(m: widget.m),
          _ => _api(),
        },
    ]);
  }

  Widget _stat(String label, String value, {String? sub}) => SizedBox(
        width: 220,
        child: CardBox(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: soft, fontSize: 13)),
            const SizedBox(height: 6),
            Text(value, style: const TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w800)),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(sub, style: const TextStyle(color: soft, fontSize: 12)),
            ],
          ]),
        ),
      );

  Widget _dashboard() {
    final f = NumberFormat('#,##0');
    final exp = DateTime.tryParse('${_d!['expires_at']}');
    final extra = Map<String, dynamic>.from(_d!['extra'] as Map? ?? {});
    final canBuyExtra = _active && _n('extra_left') < ((extra['min_left'] as num?)?.toInt() ?? 20);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!_active)
        CardBox(
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, color: brand),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _d!['renew_note'] != null
                    ? '${_d!['renew_note']}'
                    : 'No active plan this month. Choose a plan to start sending codes.',
                style: const TextStyle(color: ink),
              ),
            ),
            const SizedBox(width: 10),
            PrimaryButton('See plans', () => setState(() => _tab = 1)),
          ]),
        ),
      if (!_active) const SizedBox(height: 16),
      Wrap(spacing: 14, runSpacing: 14, children: [
        _stat('Plan', _active ? '${_d!['plan_name']}' : 'None',
            sub: _active && exp != null ? 'Monthly credits expire ${DateFormat('d MMM yyyy').format(exp)}' : null),
        _stat('Monthly credits left', f.format(_n('monthly_left')),
            sub: 'of ${f.format(_n('monthly_credits'))} this month'),
        _stat('Extra credits', f.format(_n('extra_left')), sub: 'Never expire'),
        _stat('Codes sent this month', f.format(_n('sent_this_month')),
            sub: '${f.format(_n('verified_this_month'))} verified'),
      ]),
      const SizedBox(height: 16),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Auto-renew', style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          const Text('Buy the same plan again on the 1st of each month from your Merchant Wallet.',
              style: TextStyle(color: soft)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: brand,
            value: _d!['auto_renew'] == true,
            onChanged: !_canManage || _busy ? null : _autoRenew,
            title: Text(_d!['auto_renew'] == true ? 'On' : 'Off'),
            subtitle: _canManage ? null : const Text('Only the owner or a Director can change this.'),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      CardBox(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Extra credits', style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                '${extra['credits']} credits for ${_inSfz(extra['price_ngn'])}. Available with an active plan when you '
                'have fewer than ${extra['min_left']} extra credits left. One pack at a time.',
                style: const TextStyle(color: soft),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          PrimaryButton('Buy extra', _canManage && canBuyExtra ? () => _buy('extra') : null, busy: _busy),
        ]),
      ),
    ]);
  }

  Widget _plans() {
    final plans = [for (final p in (_d!['plans'] as List? ?? [])) Map<String, dynamic>.from(p as Map)];
    final f = NumberFormat('#,##0');
    if (plans.isEmpty) return const Empty(Icons.inventory_2_outlined, 'No plans yet', 'Please check back soon.');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!_canManage)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Only the owner or a Director can buy a plan.', style: TextStyle(color: soft)),
        ),
      Wrap(spacing: 14, runSpacing: 14, children: [
        for (final p in plans)
          SizedBox(
            width: 260,
            child: CardBox(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['name']}', style: const TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(_inSfz(p['price_ngn']),
                    style: const TextStyle(color: brand, fontSize: 22, fontWeight: FontWeight.w800)),
                Text('per month, paid from your Merchant Wallet (≈ ${_inEur(p['price_ngn'])})',
                    style: const TextStyle(color: soft, fontSize: 12)),
                const SizedBox(height: 10),
                Text('${f.format(p['credits'])} codes a month', style: const TextStyle(color: ink)),
                const Text('Unused credits expire at month end', style: TextStyle(color: soft, fontSize: 12)),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: PrimaryButton(
                    _active && _d!['plan_id'] == p['id'] ? 'Current plan' : 'Buy',
                    _canManage && !(_active && _n('monthly_left') > 0) ? () => _buy('plan', plan: p) : null,
                    busy: _busy,
                  ),
                ),
              ]),
            ),
          ),
      ]),
      if (_active && _n('monthly_left') > 0)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('You have an active plan this month. When it runs out you can buy extra credits.',
              style: TextStyle(color: soft)),
        ),
    ]);
  }

  Widget _code(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFF16112B), borderRadius: BorderRadius.circular(12)),
        child: Stack(children: [
          SelectableText(text, style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 12.5)),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
              onPressed: () => copy(context, text),
            ),
          ),
        ]),
      );

  Widget _api() {
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Send and verify codes', style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 6),
        const Text(
          'Use your secret key from Developers (server side only, never in an app or website). '
          'The code arrives in the customer\'s SchatzApp notifications. Each code delivered uses 1 credit; '
          'numbers not on SchatzApp are not charged.',
          style: TextStyle(color: soft),
        ),
        const SizedBox(height: 16),
        const Text('1. Send a code', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        _code('curl -X POST $apiBase/schatzauth/send \\\n'
            '  -H "Authorization: Bearer sk_live_..." \\\n'
            '  -H "Content-Type: application/json" \\\n'
            '  -d \'{"phone": "+2348012345678"}\'\n\n'
            '# {"success": true, "request_id": "...", "recipient": "+234 ••• ••• 5678", "expires_in": 600}'),
        const SizedBox(height: 16),
        const Text('2. Verify the code the customer types', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        _code('curl -X POST $apiBase/schatzauth/verify \\\n'
            '  -H "Authorization: Bearer sk_live_..." \\\n'
            '  -H "Content-Type: application/json" \\\n'
            '  -d \'{"request_id": "...", "code": "123456"}\'\n\n'
            '# {"success": true, "verified": true}\n'
            '# wrong code: {"success": false, "verified": false, "tries_left": 4}'),
        const SizedBox(height: 16),
        const Text('Rules', style: TextStyle(color: ink, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
          '• Codes are 6 digits and expire after 10 minutes.\n'
          '• 5 wrong tries end a code; send a new one.\n'
          '• Wait 30 seconds before sending another code to the same person.\n'
          '• Monthly credits are used first, then extra credits.',
          style: TextStyle(color: soft, height: 1.5),
        ),
      ]),
    );
  }
}

class _SaRecords extends StatefulWidget {
  const _SaRecords({required this.m});
  final Merchant m;

  @override
  State<_SaRecords> createState() => _SaRecordsState();
}

class _SaRecordsState extends State<_SaRecords> {
  Map<String, dynamic>? _r;
  String? _period;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sa_records', params: {'p_merchant': widget.m.id, 'p_period': _period});
      if (mounted) setState(() => _r = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  String _month(dynamic p) {
    final d = DateTime.tryParse('$p');
    return d == null ? '$p' : DateFormat('MMMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    if (_r == null) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: brand)));
    }
    final months = [for (final x in (_r!['months'] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
    final codes = [for (final x in (_r!['codes'] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
    final sel = '${_r!['period']}';
    final f = NumberFormat('#,##0');
    TextStyle h = const TextStyle(color: soft, fontSize: 12, fontWeight: FontWeight.w700);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CardBox(
        child: months.isEmpty
            ? const Empty(Icons.calendar_month_outlined, 'No records yet', 'Months appear here once you buy a plan.')
            : Column(children: [
                Row(children: [
                  Expanded(flex: 3, child: Text('MONTH', style: h)),
                  Expanded(flex: 2, child: Text('BOUGHT', style: h)),
                  Expanded(flex: 2, child: Text('USED', style: h)),
                  Expanded(flex: 2, child: Text('UNUSED', style: h)),
                ]),
                const Divider(color: line),
                for (final mo in months)
                  InkWell(
                    onTap: () {
                      _period = '${mo['period']}';
                      _load();
                    },
                    child: Container(
                      color: '${mo['period']}' == sel ? tint : null,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                      child: Row(children: [
                        Expanded(flex: 3, child: Text(_month(mo['period']), style: const TextStyle(color: ink, fontWeight: FontWeight.w600))),
                        Expanded(flex: 2, child: Text(f.format(mo['bought']))),
                        Expanded(flex: 2, child: Text(f.format(mo['used']))),
                        Expanded(flex: 2, child: Text(f.format(mo['unused']))),
                      ]),
                    ),
                  ),
              ]),
      ),
      const SizedBox(height: 16),
      CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Codes sent in ${_month(sel)}', style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 10),
          if (codes.isEmpty)
            const Empty(Icons.lock_outline_rounded, 'No codes this month', 'Codes you send appear here.')
          else ...[
            Row(children: [
              Expanded(flex: 3, child: Text('RECIPIENT', style: h)),
              Expanded(flex: 2, child: Text('DATE', style: h)),
              Expanded(flex: 2, child: Text('TIME', style: h)),
              Expanded(flex: 2, child: Text('VERIFICATION', style: h)),
              Expanded(flex: 1, child: Text('CREDITS', style: h)),
            ]),
            const Divider(color: line),
            for (final c in codes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(flex: 3, child: Text('${c['recipient']}', style: const TextStyle(color: ink))),
                  Expanded(flex: 2, child: Text(_d(c['sent_at'], 'd MMM yyyy'))),
                  Expanded(flex: 2, child: Text(_d(c['sent_at'], 'h:mm a'))),
                  Expanded(
                    flex: 2,
                    child: Text(
                      c['verified'] == true ? 'Verified' : (c['expired'] == true ? 'Not verified' : 'Waiting'),
                      style: TextStyle(
                        color: c['verified'] == true ? green : soft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(flex: 1, child: Text('${c['credits']}')),
                ]),
              ),
          ],
        ]),
      ),
    ]);
  }

  String _d(dynamic t, String fmt) {
    final d = DateTime.tryParse('${t ?? ''}')?.toLocal();
    return d == null ? '' : DateFormat(fmt).format(d);
  }
}
