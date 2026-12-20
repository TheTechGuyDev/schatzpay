import 'dart:async';

import 'reply_assist.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'alerts.dart';
import 'data.dart';
import 'ui.dart';

// ===================================================================
// CUSTOMER SUPPORT
// Tabs: Active Customers (asked for a human, oldest first), Answering
// (my cases; Directors see all), Pending (any agent can take over) and
// Resolved (24 hours; only the owner and Directors can open the history).
// ===================================================================

/// Where a merchant's support link points. Change to the support subdomain
/// once it is set up (e.g. https://support.schatzapp.com/).
const supportLinkBase = 'https://thetechguydev.github.io/schatzapp/support/';

String supportLink(Merchant m) => '$supportLinkBase${m.row['support_username'] ?? ''}';

class SupportRepo {
  static Future<List<Map<String, dynamic>>> cases(String merchantId, String tab) async {
    final r = await sb.rpc('sp_support_cases', params: {'p_merchant': merchantId, 'p_tab': tab});
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<List<Map<String, dynamic>>> messages(String caseId) async {
    final r = await sb
        .from('support_messages')
        .select('id, sender, agent_id, agent_name, body, created_at, file_path, file_name, file_mime, file_blocked')
        .eq('case_id', caseId)
        .order('created_at', ascending: true);
    return [for (final e in r as List) Map<String, dynamic>.from(e)];
  }

  static Future<void> accept(String id) => sb.rpc('sp_support_accept', params: {'p_case': id});
  static Future<void> reply(String id, String body) =>
      sb.rpc('sp_support_reply', params: {'p_case': id, 'p_body': body});
  static Future<void> toPending(String id) => sb.rpc('sp_support_to_pending', params: {'p_case': id});
  static Future<void> resolve(String id) => sb.rpc('sp_support_resolve', params: {'p_case': id});

  static final Map<String, String> _labels = {};

  /// Merchant-side agent name: John, John 1, John 2 ...
  static Future<String> label(String merchantId, String? userId, String? fallback) async {
    if (userId == null || userId.isEmpty) return fallback ?? 'Agent';
    final k = '$merchantId/$userId';
    if (_labels.containsKey(k)) return _labels[k]!;
    try {
      final r = await sb.rpc('sp_agent_label', params: {'p_merchant': merchantId, 'p_user': userId});
      _labels[k] = '${r ?? fallback ?? 'Agent'}';
    } catch (_) {
      _labels[k] = fallback ?? 'Agent';
    }
    return _labels[k]!;
  }
}

String _time(dynamic t) {
  final d = DateTime.tryParse('${t ?? ''}')?.toLocal();
  if (d == null) return '';
  final now = DateTime.now();
  if (d.year == now.year && d.month == now.month && d.day == now.day) {
    return DateFormat('h:mm a').format(d);
  }
  return DateFormat('d MMM, h:mm a').format(d);
}

const _tabs = [
  ('active', 'Active Customers'),
  ('answering', 'Answering'),
  ('pending', 'Pending'),
  ('resolved', 'Resolved'),
];

class CustomerSupportPage extends StatefulWidget {
  const CustomerSupportPage({super.key, required this.m, required this.onSettingsSaved, this.alerts});
  final Merchant m;
  final SupportAlerts? alerts;
  final VoidCallback onSettingsSaved;

  @override
  State<CustomerSupportPage> createState() => _CustomerSupportPageState();
}

class _CustomerSupportPageState extends State<CustomerSupportPage> {
  String _tab = 'active';
  final Map<String, List<Map<String, dynamic>>> _lists = {};
  Map<String, dynamic>? _open;
  String _q = '';
  RealtimeChannel? _ch;
  Timer? _deb;
  Timer? _tick;
  final _openTick = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _loadAll();
    void changed(_) {
      _deb?.cancel();
      _deb = Timer(const Duration(milliseconds: 400), () {
        _loadAll();
        _openTick.value++;
      });
    }

    final f = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'merchant_id', value: widget.m.id);
    _ch = sb
        .channel('support-${widget.m.id}')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'support_cases', filter: f, callback: changed)
        .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'support_messages', filter: f, callback: changed)
        .subscribe();
    // Timers (10 min / 48 h / 24 h) also run when the list reloads.
    _tick = Timer.periodic(const Duration(seconds: 60), (_) => _loadAll());
  }

  @override
  void dispose() {
    _ch?.unsubscribe();
    _deb?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    for (final (k, _) in _tabs) {
      try {
        final r = await SupportRepo.cases(widget.m.id, k);
        if (!mounted) return;
        setState(() => _lists[k] = r);
      } catch (e) {
        if (mounted) setState(() => _lists[k] = []);
      }
    }
    // Keep the open case in step (it may have moved tabs).
    final o = _open;
    if (o != null && mounted) {
      Map<String, dynamic>? fresh;
      for (final l in _lists.values) {
        for (final r in l) {
          if (r['id'] == o['id']) fresh = r;
        }
      }
      setState(() => _open = fresh ?? {...o, 'status': o['status'] == 'answering' ? 'gone' : o['status']});
    }
  }

  void _select(Map<String, dynamic> r) {
    setState(() => _open = r);
    if (MediaQuery.sizeOf(context).width < 980) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(backgroundColor: Colors.white, title: Text('${r['customer_name']}')),
          body: CaseView(
            key: ValueKey(r['id']),
            m: widget.m,
            row: r,
            tick: _openTick,
            onChanged: _loadAll,
          ),
        ),
      ));
    }
  }

  Future<void> _settings() async {
    final saved = await showDialog<bool>(context: context, builder: (_) => SupportSettingsDialog(m: widget.m));
    if (saved == true) widget.onSettingsSaved();
  }

  Widget _list() {
    final rows = (_lists[_tab] ?? []).where((r) {
      if (_q.isEmpty) return true;
      return '${r['customer_name']} ${r['last_body']} ${r['case_no']} ${r['agent_label']}'
          .toLowerCase()
          .contains(_q.toLowerCase());
    }).toList();
    final title = _tabs.firstWhere((t) => t.$1 == _tab).$2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.headset_mic_rounded, color: brand),
        const SizedBox(width: 8),
        const Expanded(
          child: Text('Customer Support', style: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w800)),
        ),
        if (widget.m.isBoss)
          TextButton.icon(
            onPressed: _settings,
            icon: const Icon(Icons.smart_toy_outlined, color: brand, size: 20),
            label: const Text('Train AI & link', style: TextStyle(color: brand, fontWeight: FontWeight.w700)),
          ),
      ]),
      if (widget.alerts?.canAsk ?? false) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.notifications_active_outlined, color: brand),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('Get a sound and a pop-up when a customer needs you.',
                  style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
            ),
            TextButton(
              onPressed: () async {
                await widget.alerts!.askPermission();
                if (mounted) setState(() {});
              },
              child: const Text('Turn on alerts'),
            ),
          ]),
        ),
      ],
      if (widget.m.isBoss && '${widget.m.row['support_notes'] ?? ''}'.trim().isEmpty) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFFF4DB), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.smart_toy_outlined, color: Color(0xFF7A5200)),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('Your AI assistant has not been trained yet, so it can only give general answers.',
                  style: TextStyle(color: Color(0xFF7A5200), fontWeight: FontWeight.w600)),
            ),
            TextButton(onPressed: _settings, child: const Text('Train AI')),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      TextField(
        onChanged: (v) => setState(() => _q = v),
        decoration: field('Search customers or messages', icon: Icons.search_rounded),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, l) in _tabs)
          ChoiceChip(
            label: Text('$l${(_lists[k]?.isNotEmpty ?? false) ? ' (${_lists[k]!.length})' : ''}'),
            selected: _tab == k,
            selectedColor: brand,
            labelStyle: TextStyle(color: _tab == k ? Colors.white : ink, fontWeight: FontWeight.w600),
            showCheckmark: false,
            onSelected: (_) => setState(() => _tab = k),
          ),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        if (_tab == 'active')
          const Padding(
            padding: EdgeInsets.only(right: 6),
            child: Icon(Icons.circle, color: green, size: 10),
          ),
        Text('$title (${rows.length})', style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 15)),
      ]),
      const SizedBox(height: 8),
      if (_lists[_tab] == null)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: brand)))
      else if (rows.isEmpty)
        Empty(
          Icons.forum_outlined,
          switch (_tab) {
            'active' => 'No one is waiting',
            'answering' => 'Nothing to answer',
            'pending' => 'No pending cases',
            _ => 'No resolved cases in the last 24 hours',
          },
          _tab == 'active' ? 'New requests appear here, oldest first.' : '',
        )
      else
        for (final r in rows) _tile(r),
    ]);
  }

  Widget _tile(Map<String, dynamic> r) {
    final sel = _open?['id'] == r['id'];
    final resolved = _tab == 'resolved';
    return InkWell(
      onTap: () => _select(r),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: sel ? tint : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border(left: BorderSide(color: sel ? brand : Colors.transparent, width: 3)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['customer_name']}', style: const TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 2),
              Text(
                resolved
                    ? '${r['agent_label'] ?? 'Closed'} · ${r['case_no']}'
                    : '${switch ('${r['last_sender']}') { 'agent' => 'Agent: ', 'ai' => 'AI: ', _ => '' }}${r['last_body'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: soft, fontSize: 13),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_time(resolved ? r['resolved_at'] : r['last_at']), style: const TextStyle(color: soft, fontSize: 12)),
            const SizedBox(height: 4),
            if (resolved)
              StatusChip(r['status'] == 'resolved' ? 'Resolved' : 'Closed')
            else if (r['last_sender'] == 'customer')
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: brand, shape: BoxShape.circle),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    if (!wide) return CardBox(child: _list());
    return SizedBox(
      // Fill the screen down to the bottom (page padding is 20 top and bottom).
      height: (MediaQuery.sizeOf(context).height - 40).clamp(480.0, double.infinity),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 380,
          child: CardBox(child: SingleChildScrollView(child: _list())),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: CardBox(
            padding: EdgeInsets.zero,
            child: _open == null
                ? const Center(
                    child: Empty(Icons.chat_bubble_outline_rounded, 'Pick a conversation',
                        'Accept a customer from Active Customers to start helping.'))
                : CaseView(
                    key: ValueKey(_open!['id']),
                    m: widget.m,
                    row: _open!,
                    tick: _openTick,
                    onChanged: _loadAll,
                  ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
class CaseView extends StatefulWidget {
  const CaseView({super.key, required this.m, required this.row, required this.tick, required this.onChanged});
  final Merchant m;
  final Map<String, dynamic> row;
  final ValueNotifier<int> tick;
  final Future<void> Function() onChanged;

  @override
  State<CaseView> createState() => _CaseViewState();
}

class _CaseViewState extends State<CaseView> {
  List<Map<String, dynamic>>? _msgs;
  final Map<String, String> _names = {};
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  late Map<String, dynamic> _r = widget.row;

  String get _id => '${_r['id']}';
  String get _status => '${_r['status']}';
  bool get _mine => _r['mine'] == true;

  @override
  void initState() {
    super.initState();
    _load();
    widget.tick.addListener(_load);
  }

  @override
  void didUpdateWidget(covariant CaseView old) {
    super.didUpdateWidget(old);
    _r = widget.row;
  }

  @override
  void dispose() {
    widget.tick.removeListener(_load);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // Fresh status (the case may have been accepted, moved or closed).
      final c = await sb.from('support_cases').select('status, assigned_to').eq('id', _id).maybeSingle();
      if (c != null && mounted) {
        _r = {..._r, 'status': c['status'], 'mine': c['assigned_to'] == myId};
      }
      final list = await SupportRepo.messages(_id);
      for (final m in list) {
        final a = '${m['agent_id'] ?? ''}';
        if (a.isNotEmpty && !_names.containsKey(a)) {
          _names[a] = await SupportRepo.label(widget.m.id, a, '${m['agent_name'] ?? 'Agent'}');
        }
      }
      if (!mounted) return;
      setState(() => _msgs = list);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } catch (_) {
      if (mounted) setState(() => _msgs = []);
    }
  }

  Future<void> _do(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted && done.isNotEmpty) toast(context, done);
      await widget.onChanged();
      await _load();
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Agent sends a photo or document (only while answering).
  Future<void> _attach() async {
    if (_busy) return;
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final f = files.first;
    final bytes = await f.readAsBytes();
    if (bytes.length > 10 * 1024 * 1024) {
      if (mounted) toast(context, 'File is too large (max 10 MB)', error: true);
      return;
    }
    final ext = (f.extension ?? '').toLowerCase();
    final mime = switch (ext) {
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
    final safe = f.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '$_id/${DateTime.now().millisecondsSinceEpoch}_$safe';
    await _do(() async {
      await sb.storage.from('support-files').uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mime));
      // Photos are checked for nudity before they are delivered.
      await sb.functions.invoke('schatzpay/support/send-file', body: {
        'case_id': _id,
        'path': path,
        'name': f.name,
        'mime': mime,
        'size': bytes.length,
      });
    }, '');
  }

  Future<void> _openFile(Map<String, dynamic> m) async {
    try {
      final url = await sb.storage.from('support-files').createSignedUrl('${m['file_path']}', 600);
      web.window.open(url, '_blank');
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _busy) return;
    _text.clear();
    await _do(() => SupportRepo.reply(_id, t), '');
  }

  Widget _bubble(Map<String, dynamic> m) {
    final s = '${m['sender']}';
    if (s == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
          child: Text('${m['body']}', textAlign: TextAlign.center, style: const TextStyle(color: soft, fontSize: 12.5)),
        ),
      );
    }
    final customer = s == 'customer';
    final who = customer
        ? '${_r['customer_name']}'
        : s == 'ai'
            ? '${widget.m.name} AI Assistant'
            : (_names['${m['agent_id']}'] ?? '${m['agent_name'] ?? 'Agent'}');
    return Align(
      alignment: customer ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: customer ? Colors.white : (s == 'ai' ? const Color(0xFFEDE4FC) : const Color(0xFFE2D6FA)),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (s == 'ai') const Icon(Icons.smart_toy_outlined, size: 15, color: brand),
            if (s == 'agent') const Icon(Icons.support_agent_rounded, size: 15, color: brand),
            if (customer) const Icon(Icons.person_rounded, size: 15, color: ink),
            const SizedBox(width: 4),
            Text(who, style: TextStyle(color: customer ? ink : brand, fontWeight: FontWeight.w800, fontSize: 13)),
          ]),
          const SizedBox(height: 3),
          if ('${m['file_blocked'] ?? ''}'.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.block_rounded, size: 18, color: red),
              const SizedBox(width: 6),
              Flexible(
                child: Text('${m['file_blocked']}',
                    style: const TextStyle(color: ink, fontSize: 14.5, fontStyle: FontStyle.italic)),
              ),
            ])
          else if ('${m['file_path'] ?? ''}'.isNotEmpty)
            InkWell(
              onTap: () => _openFile(m),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                    '${m['file_mime']}'.startsWith('image/')
                        ? Icons.image_outlined
                        : Icons.insert_drive_file_outlined,
                    color: brand),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('${m['file_name'] ?? 'File'}',
                      style: const TextStyle(color: brand, decoration: TextDecoration.underline)),
                ),
              ]),
            )
          else
            SelectableText('${m['body']}', style: const TextStyle(color: ink, fontSize: 14.5, height: 1.35)),
          const SizedBox(height: 3),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(_time(m['created_at']), style: const TextStyle(color: soft, fontSize: 11)),
          ),
        ]),
      ),
    );
  }

  Widget _bottom() {
    if (_status == 'waiting' || _status == 'pending') {
      final pending = _status == 'pending';
      return Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: line),
        ),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(color: tint, shape: BoxShape.circle),
            child: const Icon(Icons.headset_mic_rounded, color: brand),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(pending ? 'Pending case' : 'Transfer to Human Support',
                  style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 15.5)),
              Text(
                  pending
                      ? 'Any agent can take this case over.'
                      : '${_r['customer_name']} is requesting to speak with a human agent.',
                  style: const TextStyle(color: soft)),
            ]),
          ),
          PrimaryButton(pending ? 'Take over' : 'Accept',
              () => _do(() => SupportRepo.accept(_id), 'You joined the conversation'),
              busy: _busy, icon: Icons.check_rounded),
        ]),
      );
    }
    if (_status == 'answering' && _mine) {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: line))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ReplyAssist(
            controller: _text,
            scope: 'merchant',
            merchantId: widget.m.id,
            chatId: _id,
            brand: brand,
          ),
          const SizedBox(height: 6),
          Row(children: [
          IconButton(
            tooltip: 'Attach a file',
            onPressed: _busy ? null : _attach,
            icon: const Icon(Icons.attach_file_rounded, color: brand),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 5,
              maxLength: 4000,
              onSubmitted: (_) => _send(),
              decoration: field('Type your reply…').copyWith(counterText: ''),
            ),
          ),
          const SizedBox(width: 10),
          IconButton.filled(
            onPressed: _busy ? null : _send,
            style: IconButton.styleFrom(backgroundColor: brand),
            icon: const Icon(Icons.send_rounded, color: Colors.white),
          ),
          ]),
        ]),
      );
    }
    final String note;
    if (_status == 'answering') {
      note = 'Being answered by ${_r['agent_label'] ?? 'another agent'}.';
    } else if (_status == 'gone') {
      note = 'This case was moved or closed.';
    } else {
      note = _status == 'resolved'
          ? 'Resolved by ${_r['agent_label'] ?? 'an agent'} · ${_r['case_no']} · ${_time(_r['resolved_at'])}'
          : 'Closed · ${_r['case_no']} · ${_time(_r['resolved_at'])}';
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: soft)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final finished = _status == 'resolved' || _status == 'closed';
    final hidden = finished && !widget.m.isBoss;
    final statusText = switch (_status) {
      'waiting' => 'Waiting for an agent · AI handled so far',
      'answering' => _mine ? 'You are answering' : 'Answering · ${_r['agent_label'] ?? ''}',
      'pending' => 'Pending',
      'resolved' => 'Finished / Resolved',
      'closed' => 'Closed',
      _ => '',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_r['customer_name']}', style: const TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Row(children: [
                Icon(Icons.circle,
                    size: 9, color: _status == 'answering' || _status == 'waiting' ? green : soft),
                const SizedBox(width: 6),
                Flexible(child: Text('$statusText  ·  ${_r['case_no']}', style: const TextStyle(color: soft, fontSize: 13))),
              ]),
            ]),
          ),
          if (_status == 'waiting')
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.smart_toy_outlined, color: brand, size: 18),
                SizedBox(width: 6),
                Text('AI Handling', style: TextStyle(color: brand, fontWeight: FontWeight.w800)),
              ]),
            ),
          if (_status == 'answering' && (_mine || widget.m.isBoss)) ...[
            TextButton.icon(
              onPressed: _busy ? null : () => _do(() => SupportRepo.toPending(_id), 'Moved to Pending'),
              icon: const Icon(Icons.schedule_rounded),
              label: const Text('Move to Pending'),
            ),
            const SizedBox(width: 6),
            PrimaryButton('Finish / Resolve', () async {
              final ok = await confirm(context, 'Mark as resolved?',
                  'The case moves to Resolved and the customer is told it is finished.', ok: 'Resolve');
              if (ok) await _do(() => SupportRepo.resolve(_id), 'Case resolved');
            }, busy: _busy, icon: Icons.task_alt_rounded),
          ],
        ]),
      ),
      Expanded(
        child: Container(
          color: pageBg,
          child: hidden
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.lock_outline_rounded, color: soft, size: 36),
                      const SizedBox(height: 10),
                      Text('Agent: ${_r['agent_label'] ?? '-'}\nCase ID: ${_r['case_no']}\n'
                          'Date: ${_time(_r['resolved_at'])}\nStatus: ${_status == 'resolved' ? 'Finished/Resolved' : 'Closed'}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: ink, height: 1.6)),
                      const SizedBox(height: 10),
                      const Text('Only Directors can open the conversation history.',
                          style: TextStyle(color: soft)),
                    ]),
                  ),
                )
              : _msgs == null
                  ? const Center(child: CircularProgressIndicator(color: brand))
                  : ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      children: [for (final m in _msgs!) _bubble(m)],
                    ),
        ),
      ),
      _bottom(),
    ]);
  }
}

// ---------------------------------------------------------------------
class SupportSettingsDialog extends StatefulWidget {
  const SupportSettingsDialog({super.key, required this.m});
  final Merchant m;

  @override
  State<SupportSettingsDialog> createState() => _SupportSettingsDialogState();
}

class _SupportSettingsDialogState extends State<SupportSettingsDialog> {
  late final _user = TextEditingController(text: '${widget.m.row['support_username'] ?? ''}');
  late final _notes = TextEditingController(text: '${widget.m.row['support_notes'] ?? ''}');
  bool _busy = false;

  String get _link => '$supportLinkBase${_user.text.trim().toLowerCase()}';

  static const _template = '''ABOUT US
- What we do:
- Where we are (address / online only):
- Opening hours: Mon to Fri 9am to 6pm, Sat 10am to 4pm (Lagos time)

PRODUCTS AND PRICES
- Product / service 1: price, what is included
- Product / service 2: price, what is included

ORDERS AND DELIVERY
- How to order:
- Delivery areas and times:
- Delivery fee:

PAYMENTS
- We accept SchatzPay (SchatzWallet). Payments show instantly.
- If a payment failed or was charged twice: pass to a person.

REFUNDS AND RETURNS
- Refund policy:
- How long refunds take:

COMMON QUESTIONS
- Q: … A: …
- Q: … A: …

ALWAYS PASS TO A PERSON
- Refund requests, failed or double payments, complaints, account problems, anything not written here.''';
  String get _button =>
      '<a href="$_link" target="_blank" rel="noopener" style="display:inline-block;padding:12px 20px;'
      'background:#5B21D6;color:#fff;border-radius:24px;font-family:sans-serif;font-weight:600;'
      'text-decoration:none">Contact Support via SchatzApp</a>';

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await sb.rpc('sp_support_settings', params: {
        'p_merchant': widget.m.id,
        'p_username': _user.text.trim(),
        'p_notes': _notes.text,
      });
      if (mounted) {
        toast(context, 'Support settings saved');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) toast(context, errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Support: link and AI training'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _user,
                onChanged: (_) => setState(() {}),
                decoration: field('Support username',
                    icon: Icons.alternate_email_rounded, helper: 'Customers search this in SchatzApp'),
              ),
              const SizedBox(height: 14),
              const Text('Support link', style: TextStyle(color: soft, fontSize: 12.5)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Expanded(child: SelectableText(_link, style: const TextStyle(color: deep))),
                  IconButton(
                      tooltip: 'Copy link',
                      onPressed: () => copy(context, _link, 'Link copied'),
                      icon: const Icon(Icons.copy_rounded, size: 20)),
                ]),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => copy(context, _button, 'Button code copied'),
                  icon: const Icon(Icons.code_rounded),
                  label: const Text('Copy "Contact Support via SchatzApp" button for your website'),
                ),
              ),
              const SizedBox(height: 22),
              const Text('Train your AI assistant',
                  style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
                child: const Text(
                  'How it works:\n'
                  '1. Your AI answers customers first, using only what you write below.\n'
                  '2. When it does not know, or the customer asks for a person, it moves the chat to '
                  'Active Customers for your team.\n'
                  '3. The more facts you add (hours, prices, delivery, refunds, common questions), the more '
                  'chats it can finish on its own.\n\n'
                  'Tips: write plain facts, one per line. Add your real answers to the questions customers ask '
                  'most. Say clearly what the AI must always pass to a person. Never add passwords or private data.',
                  style: TextStyle(color: ink, height: 1.45),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    final t = _notes.text.trim();
                    _notes.text = t.isEmpty ? _template : '$t\n\n$_template';
                  }),
                  icon: const Icon(Icons.auto_fix_high_rounded),
                  label: const Text('Insert a template to fill in'),
                ),
              ),
              TextField(
                controller: _notes,
                minLines: 10,
                maxLines: 18,
                maxLength: 6000,
                decoration: field('What the AI assistant should know',
                    hint: 'Opening hours, delivery times, refund policy, prices, FAQs…',
                    helper: 'The AI only answers from this. Anything else goes to your team.'),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => web.window.open(_link, '_blank'),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: const Text('Test it: open your support chat as a customer'),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          PrimaryButton('Save', _save, busy: _busy),
        ],
      );
}
