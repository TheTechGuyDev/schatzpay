// Merchant accounts (MP numbers) for in-person payments, their QR codes,
// linked people, and the Customer Support on/off switch.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:web/web.dart' as web;

import 'data.dart';
import 'ui.dart';

/// "Hostinger Lagos" or just "Hostinger".
/// Alias box: at most 8 words and 40 characters; extra typing is ignored.
final aliasLimit = TextInputFormatter.withFunction((o, n) {
  final words = n.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  if (n.text.length > 40 || words > 8 || (words == 8 && n.text.endsWith(' ') && !o.text.endsWith(' '))) {
    return o;
  }
  return n;
});

String accountLabel(String business, Map a) {
  final alias = '${a['alias'] ?? ''}'.trim();
  return alias.isEmpty ? business : '$business $alias';
}

/// QR code dialog with Copy and Print.
Future<void> showQrDialog(BuildContext context,
    {required String title, required String data, String? subtitle, String? caption}) {
  return showDialog(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, textAlign: TextAlign.center),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
            ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: line)),
            child: QrImageView(
              data: data,
              size: 240,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: deep),
              dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square, color: ink),
            ),
          ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(caption,
                  textAlign: TextAlign.center, style: const TextStyle(color: soft, fontSize: 12.5)),
            ),
        ]),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => copy(c, data, 'Copied'),
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copy'),
        ),
        TextButton.icon(
          onPressed: () => web.window.print(),
          icon: const Icon(Icons.print_rounded),
          label: const Text('Print'),
        ),
        PrimaryButton('Done', () => Navigator.pop(c)),
      ],
    ),
  );
}

// ===================================================================
// CUSTOMER SUPPORT ON / OFF (Settings)
// ===================================================================
class SupportToggleCard extends StatefulWidget {
  const SupportToggleCard({super.key, required this.m, required this.onChanged});
  final Merchant m;
  final VoidCallback onChanged;
  @override
  State<SupportToggleCard> createState() => _SupportToggleCardState();
}

class _SupportToggleCardState extends State<SupportToggleCard> {
  late bool _on = widget.m.row['support_enabled'] != false;
  bool _busy = false;

  Future<void> _set(bool v) async {
    if (!v) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Turn off Customer Support?'),
          content: const Text(
              'Customers will not find your business in SchatzApp, open chats close and are '
              'cleared from customers\' chat lists, and staff lose the Customer Support page. '
              'You can turn it back on at any time.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            PrimaryButton('Turn off', () => Navigator.pop(c, true), danger: true),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      await sb.rpc('sp_set_support_enabled', params: {'p_merchant': widget.m.id, 'p_on': v});
      widget.m.row['support_enabled'] = v;
      if (mounted) {
        setState(() => _on = v);
        toast(context, v ? 'Customer Support is on' : 'Customer Support is off');
      }
      widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => CardBox(
        child: Row(children: [
          const Icon(Icons.headset_mic_rounded, color: brand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Customer Support',
                  style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                  _on
                      ? 'On: customers can find you in SchatzApp and message your team.'
                      : 'Off: you are hidden from SchatzApp search and no one can message you.',
                  style: const TextStyle(color: soft)),
            ]),
          ),
          _busy
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : Switch(value: _on, onChanged: widget.m.isOwner || widget.m.isBoss ? _set : null),
        ]),
      );
}

// ===================================================================
// MERCHANT ACCOUNTS PAGE
// ===================================================================
class MerchantAccountsPage extends StatefulWidget {
  const MerchantAccountsPage({super.key, required this.m});
  final Merchant m;
  @override
  State<MerchantAccountsPage> createState() => _MerchantAccountsPageState();
}

class _MerchantAccountsPageState extends State<MerchantAccountsPage> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await sb.rpc('sp_accounts', params: {'p_merchant': widget.m.id});
      if (mounted) setState(() => _d = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
  }

  List<Map<String, dynamic>> get _accounts =>
      [for (final a in (_d?['accounts'] as List? ?? [])) Map<String, dynamic>.from(a as Map)];
  int get _limit => (_d?['limit'] as num?)?.toInt() ?? 8;

  Future<String?> _ask(String title, String label,
      {String initial = '', String? helper, bool alias = false}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: c,
              autofocus: true,
              // Alias: typing stops at 8 words / 40 characters.
              inputFormatters: alias ? [aliasLimit] : null,
              decoration: field(label, helper: helper)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          PrimaryButton('Save', () => Navigator.pop(d, c.text.trim())),
        ],
      ),
    );
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) toast(context, done);
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _generate() async {
    final alias = await _ask('Generate account', 'Alias (optional)',
        helper: 'Up to 8 words (40 characters), e.g. Lagos, Ikeja, POS 2', alias: true);
    if (alias == null) return;
    await _run(() async {
      await sb.rpc('sp_generate_account', params: {'p_merchant': widget.m.id, 'p_alias': alias});
    }, 'Account generated');
  }

  Future<void> _alias(Map a) async {
    final v = await _ask('Account alias', 'Alias (optional)',
        initial: '${a['alias'] ?? ''}',
        helper: 'Up to 8 words (40 characters). Leave empty to remove.',
        alias: true);
    if (v == null) return;
    await _run(() async {
      await sb.rpc('sp_set_account_alias', params: {'p_account': a['id'], 'p_alias': v});
    }, 'Alias saved');
  }

  Future<void> _link(Map a) async {
    final v = await _ask('Link a person', 'Schatz account number or @username',
        helper: 'They see this account\'s payments (last 2 months) in SchatzApp.');
    if (v == null || v.isEmpty) return;
    await _run(() async {
      await sb.rpc('sp_link_person', params: {'p_account': a['id'], 'p_who': v});
    }, 'Person linked');
  }

  Future<void> _unlink(Map a, Map p) async {
    await _run(() async {
      await sb.rpc('sp_unlink_person', params: {'p_account': a['id'], 'p_user': p['user_id']});
    }, 'Access removed');
  }

  /// Owner switches an account off (not searchable, can't be paid) or on.
  /// An account suspended by SchatzPay Admin can only be reactivated by Admin.
  Future<void> _toggle(Map a) async {
    final off = a['status'] == 'active';
    if (off) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Deactivate ${a['account_number']}?'),
          content: const Text('Customers can\'t find or pay this account until you reactivate it. '
              'Its payment history is kept.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            PrimaryButton('Deactivate', () => Navigator.pop(c, true), danger: true),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _run(() async {
      await sb.rpc('sp_owner_set_account_status',
          params: {'p_account': a['id'], 'p_active': !off});
    }, off ? 'Account deactivated' : 'Account reactivated');
  }

  Future<void> _requestMore() async {
    final count = TextEditingController(text: '2');
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Ask for more accounts'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'SchatzPay Admin reviews every request. One requirement: all your current accounts '
                'are active and each has received at least €1,000. Admin may ask for more details.',
                style: TextStyle(color: soft)),
            const SizedBox(height: 12),
            TextField(controller: count, keyboardType: TextInputType.number, decoration: field('How many more?')),
            const SizedBox(height: 10),
            TextField(
                controller: reason,
                maxLines: 3,
                decoration: field('Why do you need them?', hint: 'Branches, tills, departments...')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          PrimaryButton('Send request', () => Navigator.pop(d, true)),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await sb.rpc('sp_request_more_accounts', params: {
        'p_merchant': widget.m.id,
        'p_count': int.tryParse(count.text.trim()) ?? 1,
        'p_reason': reason.text.trim(),
      });
    }, 'Request sent to SchatzPay Admin');
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Text(_error!, style: const TextStyle(color: red));
    if (_d == null) return const Center(child: CircularProgressIndicator());
    final business = '${_d!['business_name'] ?? widget.m.name}';
    final used = _accounts.length;
    final canGenerate = widget.m.isBoss && _d!['verified'] == true && used < _limit;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      PageTitle('Merchant accounts',
          sub: 'Account numbers for in-person payments (tills, branches, POS). '
              'Customers pay them in SchatzApp by scanning the QR code or typing the number.',
          action: canGenerate
              ? PrimaryButton('Generate account', _busy ? null : _generate, icon: Icons.add_rounded)
              : null),
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(20)),
          child: Text('Merchant accounts: $used/$_limit',
              style: const TextStyle(color: deep, fontWeight: FontWeight.w800)),
        ),
        if (_d!['verified'] != true)
          const Text('Only verified businesses can generate accounts.', style: TextStyle(color: soft)),
        if (used >= _limit && widget.m.isOwner)
          _d!['pending_request'] == true
              ? const Text('Your request for more accounts is with SchatzPay Admin.',
                  style: TextStyle(color: soft))
              : TextButton.icon(
                  onPressed: _requestMore,
                  icon: const Icon(Icons.add_business_rounded),
                  label: const Text('Ask Admin for more accounts')),
      ]),
      const SizedBox(height: 16),
      if (_accounts.isEmpty)
        const Empty(Icons.storefront_rounded, 'No accounts yet',
            'Generate an account for each till, branch or payment point.'),
      for (final a in _accounts) _accountCard(business, a),
    ]);
  }

  Widget _accountCard(String business, Map<String, dynamic> a) {
    final linked = [for (final p in (a['linked'] as List? ?? [])) Map<String, dynamic>.from(p as Map)];
    final suspended = a['status'] == 'suspended';
    final eur = NumberFormat('#,##0.00').format((a['received_eur'] as num?) ?? 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CardBox(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.storefront_rounded, color: brand),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(accountLabel(business, a),
                    style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
                SelectableText('${a['account_number']}',
                    style: const TextStyle(color: deep, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
              ]),
            ),
            if (suspended) StatusChip(a['suspended_by_admin'] == true ? 'suspended' : 'inactive'),
          ]),
          const SizedBox(height: 8),
          Text('Received €$eur · ${a['payments'] ?? 0} payments',
              style: const TextStyle(color: soft, fontSize: 13)),
          if (a['period_end'] != null)
            Text('This total resets every 18 months. Next reset: ${_date(a['period_end'])}',
                style: const TextStyle(color: soft, fontSize: 12)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
              onPressed: () => showQrDialog(context,
                  title: 'Account QR code',
                  subtitle: '${accountLabel(business, a)}\n${a['account_number']}',
                  data: '${a['account_number']}',
                  caption: 'Print this for your till. Customers scan it in SchatzApp and type the amount.'),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('QR code'),
            ),
            OutlinedButton.icon(
              onPressed: () => copy(context, '${a['account_number']}', 'Account number copied'),
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy number'),
            ),
            if (widget.m.isBoss)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _alias(a),
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Alias'),
              ),
            if (widget.m.isOwner)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _toggle(a),
                icon: Icon(suspended ? Icons.play_circle_outline_rounded : Icons.pause_circle_outline_rounded,
                    color: suspended ? green : red),
                label: Text(suspended ? 'Reactivate' : 'Deactivate',
                    style: TextStyle(color: suspended ? green : red)),
              ),
            if (widget.m.isBoss && linked.length < 8)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _link(a),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text('Link person (${linked.length}/8)'),
              ),
          ]),
          if (linked.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Linked people (see this account\'s payments, last 2 months)',
                style: TextStyle(color: soft, fontSize: 12.5)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final p in linked)
                InputChip(
                  avatar: const Icon(Icons.person_rounded, size: 18),
                  label: Text('${p['name']}${p['username'] != null ? ' (@${p['username']})' : ''}'),
                  onDeleted: widget.m.isBoss && !_busy ? () => _unlink(a, p) : null,
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

String _date(dynamic v) {
  final d = DateTime.tryParse('$v');
  return d == null ? '' : DateFormat('d MMM yyyy').format(d.toLocal());
}
