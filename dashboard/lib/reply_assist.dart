import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reply helpers for support agents, shown above the reply box:
///  * shortcuts: type /hello (or tap one) to drop in a saved reply;
///  * AI suggested replies: three drafts to copy or edit before sending;
///  * Manage: add, edit or delete this team's shortcuts.
///
/// [scope]: 'app' (SchatzApp Admin), 'schatzpay' (SchatzPay Admin inbox) or
/// 'merchant' (merchant Customer Support, with [merchantId]).
/// [kind]/[chatId]: which chat the AI reads ('app': case id, 'schatzpay':
/// merchant id, 'merchant': case id).
class ReplyAssist extends StatefulWidget {
  const ReplyAssist({
    super.key,
    required this.controller,
    required this.scope,
    required this.chatId,
    this.merchantId,
    this.brand = const Color(0xFF7C3AED),
  });

  final TextEditingController controller;
  final String scope;
  final String? chatId;
  final String? merchantId;
  final Color brand;

  @override
  State<ReplyAssist> createState() => _ReplyAssistState();
}

class _ReplyAssistState extends State<ReplyAssist> {
  SupabaseClient get _sb => Supabase.instance.client;

  List<Map<String, dynamic>> _shortcuts = [];
  List<String> _suggestions = [];
  bool _suggesting = false;
  String? _error;
  String? _lastChat;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _loadShortcuts();
  }

  @override
  void didUpdateWidget(covariant ReplyAssist old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
    if (old.merchantId != widget.merchantId || old.scope != widget.scope) {
      _loadShortcuts();
    }
    if (widget.chatId != _lastChat) {
      _lastChat = widget.chatId;
      _suggestions = [];
      _error = null;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  Future<void> _loadShortcuts() async {
    try {
      final r = await _sb.rpc('support_shortcuts_list', params: {
        'p_scope': widget.scope,
        'p_merchant': widget.merchantId,
      });
      if (!mounted) return;
      setState(() => _shortcuts = [
            for (final e in (r as List? ?? [])) Map<String, dynamic>.from(e as Map),
          ]);
    } catch (_) {
      // Shortcuts are a helper; the reply box still works without them.
    }
  }

  /// "/hello " (code then a space) turns into the saved reply.
  void _onText() {
    final t = widget.controller.text;
    final m = RegExp(r'(^|\s)(/[a-z0-9_]{1,24}) $').firstMatch(t);
    if (m != null) {
      final code = m.group(2)!;
      final hit = _shortcuts.where((s) => s['code'] == code).toList();
      if (hit.isNotEmpty) {
        final start = m.start + m.group(1)!.length;
        final next = t.replaceRange(start, t.length, '${hit.first['body']}');
        widget.controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
        return;
      }
    }
    if (mounted) setState(() {});
  }

  String? get _typedCode {
    final m = RegExp(r'(^|\s)(/[a-z0-9_]*)$').firstMatch(widget.controller.text);
    return m?.group(2);
  }

  void _use(String text, {String? replaceCode}) {
    var t = widget.controller.text;
    if (replaceCode != null && t.endsWith(replaceCode)) {
      t = t.substring(0, t.length - replaceCode.length) + text;
    } else {
      t = t.trim().isEmpty ? text : '$t $text';
    }
    widget.controller.value = TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }

  Future<void> _suggest() async {
    final id = widget.chatId;
    if (id == null) return;
    setState(() {
      _suggesting = true;
      _error = null;
    });
    try {
      final res = await _sb.functions.invoke(
        'schatzpay/support/suggest',
        body: {'kind': widget.scope, 'id': id},
      );
      final data = res.data is Map ? res.data as Map : {};
      final list = [for (final s in (data['suggestions'] as List? ?? [])) '$s'];
      if (!mounted) return;
      setState(() {
        _suggestions = list;
        if (list.isEmpty) _error = 'No suggestions for this chat yet.';
      });
    } catch (e) {
      if (!mounted) return;
      var msg = 'Could not get suggestions right now.';
      if (e is FunctionException && e.details is Map && (e.details as Map)['message'] != null) {
        msg = '${(e.details as Map)['message']}';
      }
      setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _suggesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _typedCode;
    final matches = code == null
        ? const <Map<String, dynamic>>[]
        : _shortcuts.where((s) => '${s['code']}'.startsWith(code)).toList();
    final chipStyle = TextStyle(fontSize: 12, color: widget.brand, fontWeight: FontWeight.w600);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (matches.isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 180),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.black12),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final s in matches)
                  ListTile(
                    dense: true,
                    title: Text('${s['code']}', style: chipStyle),
                    subtitle: Text('${s['body']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => _use('${s['body']}', replaceCode: code),
                  ),
              ],
            ),
          ),
        if (_suggestions.isNotEmpty) ...[
          for (final s in _suggestions)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              decoration: BoxDecoration(
                color: widget.brand.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: widget.brand.withValues(alpha: 0.25)),
              ),
              child: Row(children: [
                Expanded(child: Text(s, style: const TextStyle(fontSize: 12.5))),
                IconButton(
                  tooltip: 'Use and edit',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_note_rounded, color: widget.brand, size: 20),
                  onPressed: () {
                    widget.controller.value = TextEditingValue(
                      text: s,
                      selection: TextSelection.collapsed(offset: s.length),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Copy',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.copy_rounded, color: widget.brand, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: s));
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)
                          ?.showSnackBar(const SnackBar(content: Text('Copied')));
                    }
                  },
                ),
              ]),
            ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(_error!, style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            TextButton.icon(
              onPressed: _suggesting || widget.chatId == null ? null : _suggest,
              icon: _suggesting
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: widget.brand),
                    )
                  : Icon(Icons.auto_awesome_rounded, size: 16, color: widget.brand),
              label: Text(_suggesting ? 'Thinking…' : 'Suggest replies', style: chipStyle),
            ),
            if (_suggestions.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _suggestions = []),
                child: const Text('Hide', style: TextStyle(fontSize: 12)),
              ),
            for (final s in _shortcuts.take(6))
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${s['code']}', style: chipStyle),
                  tooltip: '${s['body']}',
                  onPressed: () => _use('${s['body']}'),
                ),
              ),
            IconButton(
              tooltip: 'Manage shortcuts',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.tune_rounded, size: 18, color: widget.brand),
              onPressed: () async {
                await showDialog<void>(
                  context: context,
                  builder: (_) => _ShortcutsDialog(
                    scope: widget.scope,
                    merchantId: widget.merchantId,
                    brand: widget.brand,
                  ),
                );
                _loadShortcuts();
              },
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ShortcutsDialog extends StatefulWidget {
  const _ShortcutsDialog({required this.scope, this.merchantId, required this.brand});
  final String scope;
  final String? merchantId;
  final Color brand;

  @override
  State<_ShortcutsDialog> createState() => _ShortcutsDialogState();
}

class _ShortcutsDialogState extends State<_ShortcutsDialog> {
  SupabaseClient get _sb => Supabase.instance.client;
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String? _editId;
  final _code = TextEditingController();
  final _body = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    _body.dispose();
    super.dispose();
  }

  String _msg(Object e) {
    final s = e is PostgrestException ? e.message : '$e';
    return s.replaceFirst('Exception: ', '');
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc('support_shortcuts_list', params: {
        'p_scope': widget.scope,
        'p_merchant': widget.merchantId,
      });
      if (mounted) {
        setState(() => _rows = [
              for (final e in (r as List? ?? [])) Map<String, dynamic>.from(e as Map),
            ]);
      }
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e));
    }
  }

  void _edit(Map<String, dynamic>? s) {
    setState(() {
      _editId = s?['id'] as String?;
      _code.text = s == null ? '' : '${s['code']}';
      _body.text = s == null ? '' : '${s['body']}';
      _error = null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _sb.rpc('support_shortcut_save', params: {
        'p_scope': widget.scope,
        'p_merchant': widget.merchantId,
        'p_id': _editId,
        'p_code': _code.text.trim(),
        'p_body': _body.text.trim(),
      });
      _editId = null;
      _code.clear();
      _body.clear();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(String id) async {
    setState(() => _busy = true);
    try {
      await _sb.rpc('support_shortcut_delete', params: {'p_id': id});
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = _code.text.isNotEmpty || _body.text.isNotEmpty || _editId != null;
    return AlertDialog(
      title: const Text('Reply shortcuts'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text(
            'Type a shortcut followed by a space in the reply box (for example /hello ) to insert the saved reply.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: _rows == null
                ? const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                : ListView(shrinkWrap: true, children: [
                    for (final s in _rows!)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${s['code']}',
                            style: TextStyle(color: widget.brand, fontWeight: FontWeight.w700)),
                        subtitle: Text('${s['body']}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'Edit',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: _busy ? null : () => _edit(s),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                            onPressed: _busy ? null : () => _delete('${s['id']}'),
                          ),
                        ]),
                      ),
                  ]),
          ),
          const Divider(),
          Text(_editId == null ? 'Add a shortcut' : 'Edit shortcut',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'Shortcut', hintText: '/hello', isDense: true),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _body,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Reply text', isDense: true),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
        ]),
      ),
      actions: [
        if (editing)
          TextButton(onPressed: _busy ? null : () => _edit(null), child: const Text('Clear')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: widget.brand),
          onPressed: _busy ? null : _save,
          child: Text(_editId == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
