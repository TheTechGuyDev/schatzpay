import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

import 'data.dart';
import 'logo.dart';
import 'ui.dart';

// ===================================================================
// Business verification: 3 slides
//  1. Business information  2. Business documents  3. Owners & directors
// New businesses: slide 1 creates the merchant. Existing ones edit here.
// Every "Next" saves, so nothing is lost.
// ===================================================================

const businessTypes = [
  'Sole proprietorship (registered business name)',
  'Partnership',
  'Private limited company (Ltd)',
  'Public limited company (Plc)',
  'Incorporated trustees / NGO',
  'Individual (not registered)',
];
const categories = [
  'Online store', 'Food and drinks', 'Fashion', 'Electronics', 'Services', 'Education',
  'Events and tickets', 'Travel', 'Health', 'Software and hosting', 'Charity', 'Other',
];
const countries = [
  'Nigeria', 'Ghana', 'Kenya', 'South Africa', 'Cameroon', 'Benin', 'Togo', 'Côte d\'Ivoire',
  'Senegal', 'Rwanda', 'Uganda', 'Tanzania', 'Egypt', 'United Kingdom', 'United States',
  'Canada', 'Germany', 'France', 'Netherlands', 'United Arab Emirates', 'China', 'India', 'Other',
];
const idTypes = [
  'National ID (NIN)', 'International passport', 'Driver\'s licence', 'Voter\'s card', 'Residence permit',
];

bool isRegistered(String? type) => (type ?? '').isNotEmpty && type != 'Individual (not registered)';

const _kycBucket = 'merchant-kyc';

/// Uploads a picked file into the merchant's private folder. Returns the path.
Future<String?> pickAndUpload(BuildContext context, String merchantId, String kind, {bool imageOnly = false}) async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: imageOnly ? ['jpg', 'jpeg', 'png', 'webp'] : ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
  );
  if (files.isEmpty) return null;
  final f = files.first;
  final bytes = await f.readAsBytes();
  if (bytes.length > 10 * 1024 * 1024) {
    if (context.mounted) toast(context, 'That file is too large (max 10 MB)', error: true);
    return null;
  }
  final ext = (f.extension ?? 'jpg').toLowerCase();
  return uploadBytes(merchantId, kind, bytes, ext);
}

Future<String> uploadBytes(String merchantId, String kind, Uint8List bytes, String ext) async {
  final mime = ext == 'pdf' ? 'application/pdf' : ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
  final path = '$merchantId/$kind-${DateTime.now().millisecondsSinceEpoch}.$ext';
  await sb.storage.from(_kycBucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
  return path;
}

Future<void> openPrivateFile(BuildContext context, String path) async {
  try {
    final url = await sb.storage.from(_kycBucket).createSignedUrl(path, 300);
    web.window.open(url, '_blank');
  } catch (e) {
    if (context.mounted) toast(context, errText(e), error: true);
  }
}

class KycWizard extends StatefulWidget {
  const KycWizard({super.key, this.merchant, required this.onDone, this.startAt = 0});
  final Merchant? merchant; // null = new business
  final VoidCallback onDone;
  final int startAt;

  @override
  State<KycWizard> createState() => _KycWizardState();
}

class _KycWizardState extends State<KycWizard> {
  late int _step = widget.startAt;
  String? _merchantId;
  bool _busy = false;
  String? _error;
  List<String> _missing = [];

  // slide 1
  final _c = <String, TextEditingController>{
    for (final k in [
      'business_name', 'trading_name', 'registration_number', 'description',
      'business_email', 'business_phone', 'website', 'address', 'logo_url', 'tin',
    ])
      k: TextEditingController(),
  };
  String? _type, _country = 'Nigeria', _category;
  DateTime? _regDate;

  // slide 2 (storage paths)
  String? _cert, _taxCert, _addrProof;

  // slide 3
  List<Map<String, dynamic>> _directors = [];

  @override
  void initState() {
    super.initState();
    _merchantId = widget.merchant?.id;
    if (widget.merchant != null) _fill(widget.merchant!.row);
    if (_merchantId != null) _loadDirectors();
  }

  void _fill(Map<String, dynamic> r) {
    for (final e in _c.entries) {
      e.value.text = '${r[e.key] ?? ''}';
    }
    _type = businessTypes.contains(r['business_type']) ? '${r['business_type']}' : null;
    _country = countries.contains(r['country_of_registration']) ? '${r['country_of_registration']}' : 'Nigeria';
    _category = categories.contains(r['category']) ? '${r['category']}' : null;
    _regDate = DateTime.tryParse('${r['registration_date'] ?? ''}');
    _cert = r['doc_certificate'] as String?;
    _taxCert = r['doc_tax_certificate'] as String?;
    _addrProof = r['doc_address_proof'] as String?;
  }

  Future<void> _loadDirectors() async {
    try {
      final r = await sb
          .from('merchant_directors')
          .select()
          .eq('merchant_id', _merchantId!)
          .order('created_at', ascending: true);
      if (mounted) setState(() => _directors = [for (final e in r as List) Map<String, dynamic>.from(e)]);
    } catch (_) {}
  }

  String _t(String k) => _c[k]!.text.trim();

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  // ---------- save each slide ----------
  Future<void> _saveSlide1() => _run(() async {
        final reg = isRegistered(_type);
        final problems = <String>[
          if (_t('business_name').length < 2) 'Business / company name',
          if (_country == null) 'Country of registration',
          if (_type == null) 'Business type',
          if (_category == null) 'Industry / category',
          if (_t('description').isEmpty) 'Description of business activities',
          if (reg && _t('registration_number').isEmpty) 'Registration number',
          if (reg && _regDate == null) 'Date of registration',
        ];
        if (problems.isNotEmpty) throw 'Please fill in: ${problems.join(', ')}';
        if (_merchantId == null) {
          _merchantId = await Repo.register({'name': _t('business_name')});
        }
        await sb.rpc('sp_save_business', params: {
          'p_merchant': _merchantId,
          'p': {
            for (final k in [
              'business_name', 'trading_name', 'description', 'business_email', 'business_phone',
              'website', 'address', 'logo_url',
            ])
              k: _t(k),
            'registration_number': reg ? _t('registration_number') : '',
            'registration_date': reg && _regDate != null ? DateFormat('yyyy-MM-dd').format(_regDate!) : '',
            'business_type': _type,
            'country_of_registration': _country,
            'category': _category,
          },
        });
        if (mounted) setState(() => _step = 1);
      });

  Future<void> _saveSlide2() => _run(() async {
        final reg = isRegistered(_type);
        final problems = <String>[
          if (reg && _cert == null) 'Certificate of Incorporation',
          if (reg && _t('tin').isEmpty) 'Tax Identification Number (TIN)',
          if (_addrProof == null) 'Proof of business address',
        ];
        if (problems.isNotEmpty) throw 'Please add: ${problems.join(', ')}';
        await sb.rpc('sp_save_business', params: {
          'p_merchant': _merchantId,
          'p': {
            'tin': _t('tin'),
            'doc_certificate': _cert ?? '',
            'doc_tax_certificate': _taxCert ?? '',
            'doc_address_proof': _addrProof ?? '',
          },
        });
        if (mounted) setState(() => _step = 2);
      });

  Future<void> _submit() => _run(() async {
        final r = Map<String, dynamic>.from(await sb.rpc('sp_submit_kyc', params: {'p_merchant': _merchantId}) as Map);
        if (r['success'] == true) {
          if (mounted) toast(context, 'Submitted for review. We\'ll let you know once it\'s approved.');
          widget.onDone();
        } else {
          setState(() => _missing = [for (final m in (r['missing'] as List? ?? const [])) '$m']);
        }
      });

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) => CardBox(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _progress(),
          const SizedBox(height: 22),
          switch (_step) {
            0 => _slide1(),
            1 => _slide2(),
            _ => _slide3(),
          },
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(10)),
              child: Text(_error!, style: const TextStyle(color: red)),
            ),
          ],
          const SizedBox(height: 20),
          Row(children: [
            if (_step > 0)
              TextButton.icon(
                onPressed: _busy ? null : () => setState(() => _step--),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back'),
              ),
            const Spacer(),
            if (_step == 0) PrimaryButton('Save and continue', _saveSlide1, busy: _busy, icon: Icons.arrow_forward_rounded),
            if (_step == 1) PrimaryButton('Save and continue', _saveSlide2, busy: _busy, icon: Icons.arrow_forward_rounded),
            if (_step == 2) PrimaryButton('Submit for review', _submit, busy: _busy, icon: Icons.verified_rounded),
          ]),
        ]),
      );

  Widget _progress() {
    const titles = ['Business information', 'Business documents', 'Owners and directors'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Step ${_step + 1} of 3', style: const TextStyle(color: brand, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(titles[_step], style: const TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 12),
      Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: GestureDetector(
              onTap: _merchantId == null || _busy ? null : () => setState(() => _step = i),
              child: Container(
                height: 6,
                margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
                decoration: BoxDecoration(
                  color: i <= _step ? brand : line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
      ]),
    ]);
  }

  Widget _gap() => const SizedBox(height: 14);

  Widget _text(String k, String label, {IconData? icon, int lines = 1, String? hint, String? helper}) =>
      TextField(controller: _c[k], maxLines: lines, decoration: field(label, icon: icon, hint: hint, helper: helper));

  Widget _drop(String label, String? value, List<String> items, ValueChanged<String?> on, {IconData? icon}) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        items: [for (final c in items) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))],
        onChanged: on,
        decoration: field(label, icon: icon),
      );

  Widget _date(String label, DateTime? value, ValueChanged<DateTime> on, {DateTime? first, DateTime? last}) => InkWell(
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime(2015),
            firstDate: first ?? DateTime(1900),
            lastDate: last ?? DateTime.now(),
          );
          if (d != null) on(d);
        },
        child: InputDecorator(
          decoration: field(label, icon: Icons.event_rounded),
          child: Text(value == null ? 'Choose a date' : DateFormat('d MMMM yyyy').format(value),
              style: TextStyle(color: value == null ? soft : ink)),
        ),
      );

  Widget _twoCols(Widget a, Widget b) => LayoutBuilder(
        builder: (_, c) => c.maxWidth > 620
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: 14),
                Expanded(child: b),
              ])
            : Column(children: [a, _gap(), b]),
      );

  Widget _slide1() {
    final reg = isRegistered(_type);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _twoCols(
        _text('business_name', 'Business / company name *', icon: Icons.storefront_rounded),
        _text('trading_name', 'Trading name (if different)', icon: Icons.label_rounded),
      ),
      _gap(),
      _twoCols(
        _drop('Business type *', _type, businessTypes, (v) => setState(() => _type = v), icon: Icons.business_rounded),
        _drop('Country of registration *', _country, countries, (v) => setState(() => _country = v), icon: Icons.flag_rounded),
      ),
      if (reg) ...[
        _gap(),
        _twoCols(
          _text('registration_number', 'Registration number (RC / BN) *', icon: Icons.numbers_rounded),
          _date('Date of registration *', _regDate, (d) => setState(() => _regDate = d)),
        ),
      ],
      _gap(),
      _drop('Industry / category *', _category, categories, (v) => setState(() => _category = v), icon: Icons.category_rounded),
      _gap(),
      _text('description', 'Description of business activities *', icon: Icons.notes_rounded, lines: 3,
          hint: 'What you sell, who your customers are, and how you deliver'),
      const SizedBox(height: 22),
      const Text('Contact', style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 10),
      _twoCols(
        _text('business_email', 'Business email', icon: Icons.email_rounded),
        _text('business_phone', 'Business phone', icon: Icons.phone_rounded),
      ),
      _gap(),
      _twoCols(
        _text('website', 'Website', icon: Icons.language_rounded, hint: 'https://'),
        _text('address', 'Business address', icon: Icons.location_on_rounded),
      ),
      _gap(),
      LogoField(
        controller: _c['logo_url']!,
        folder: widget.merchant?.id ?? 'u-$myId',
        name: _c['business_name']?.text ?? '',
      ),
    ]);
  }

  Widget _docTile(String title, String sub, String? path, bool required, ValueChanged<String?> on, String kind) =>
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: path != null ? const Color(0xFFF2FBF5) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: path != null ? const Color(0xFFBFE8CF) : line),
        ),
        child: Row(children: [
          Icon(path != null ? Icons.check_circle_rounded : Icons.upload_file_rounded,
              color: path != null ? green : brand, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$title${required ? ' *' : ''}', style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
              Text(path != null ? 'Uploaded' : sub, style: const TextStyle(color: soft, fontSize: 12.5)),
            ]),
          ),
          if (path != null)
            TextButton(onPressed: () => openPrivateFile(context, path), child: const Text('View')),
          OutlinedButton(
            onPressed: _busy || _merchantId == null
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      final p = await pickAndUpload(context, _merchantId!, kind);
                      if (p != null) on(p);
                    } catch (e) {
                      if (mounted) toast(context, errText(e), error: true);
                    }
                    if (mounted) setState(() => _busy = false);
                  },
            child: Text(path != null ? 'Replace' : 'Upload'),
          ),
        ]),
      );

  Widget _slide2() {
    final reg = isRegistered(_type);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('PDF, JPG or PNG, up to 10 MB each. Only you and the SchatzPay review team can open these.',
          style: TextStyle(color: soft)),
      const SizedBox(height: 16),
      if (reg)
        _docTile('Certificate of Incorporation', 'Or your official registration certificate / extract', _cert, true,
            (p) => setState(() => _cert = p), 'certificate'),
      TextField(
        controller: _c['tin'],
        decoration: field('Tax Identification Number (TIN)${reg ? ' *' : ''}',
            icon: Icons.receipt_long_rounded, helper: reg ? null : 'If you have one'),
      ),
      const SizedBox(height: 14),
      _docTile('Tax registration certificate', 'Optional, if you were issued one', _taxCert, false,
          (p) => setState(() => _taxCert = p), 'tax-certificate'),
      _docTile('Proof of business address', 'Utility bill, bank statement or tenancy agreement (last 3 months)',
          _addrProof, true, (p) => setState(() => _addrProof = p), 'address-proof'),
    ]);
  }

  Widget _slide3() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(
            'Add the business owner and every director. Each person needs an ID, a selfie and a signature.',
            style: TextStyle(color: soft)),
        const SizedBox(height: 16),
        if (_directors.isEmpty)
          const Empty(Icons.badge_rounded, 'No one added yet', 'Add the owner first.'),
        for (final d in _directors) _directorCard(d),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _editDirector(null),
            icon: const Icon(Icons.person_add_rounded),
            label: Text(_directors.isEmpty ? 'Add owner' : 'Add another director'),
          ),
        ),
        if (_missing.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFFFF4DB), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Still needed before review:', style: TextStyle(color: Color(0xFF7A5200), fontWeight: FontWeight.w700)),
              for (final m in _missing) Text('• $m', style: const TextStyle(color: Color(0xFF7A5200))),
            ]),
          ),
        ],
      ]);

  Widget _directorCard(Map<String, dynamic> d) {
    final complete = d['date_of_birth'] != null &&
        '${d['nationality'] ?? ''}'.isNotEmpty &&
        '${d['residential_address'] ?? ''}'.isNotEmpty &&
        d['id_document'] != null &&
        d['selfie'] != null &&
        d['signature'] != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
      child: Row(children: [
        CircleAvatar(
          backgroundColor: tint,
          child: Text('${d['full_name']}'.characters.first.toUpperCase(),
              style: const TextStyle(color: brand, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d['full_name']}', style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
            Text(
              '${d['role'] == 'owner' ? 'Owner' : 'Director'} · ${complete ? 'Complete' : 'Missing details'}',
              style: TextStyle(color: complete ? green : const Color(0xFF9A6700), fontSize: 12.5),
            ),
          ]),
        ),
        TextButton(onPressed: () => _editDirector(d), child: const Text('Edit')),
        IconButton(
          tooltip: 'Remove',
          icon: const Icon(Icons.delete_outline_rounded, color: red),
          onPressed: () async {
            if (!await confirm(context, 'Remove ${d['full_name']}?', 'Their details will be deleted.',
                ok: 'Remove', danger: true)) {
              return;
            }
            try {
              await sb.rpc('sp_delete_director', params: {'p_merchant': _merchantId, 'p_id': d['id']});
              _loadDirectors();
            } catch (e) {
              if (mounted) toast(context, errText(e), error: true);
            }
          },
        ),
      ]),
    );
  }

  Future<void> _editDirector(Map<String, dynamic>? d) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DirectorDialog(
        merchantId: _merchantId!,
        initial: d,
        defaultRole: _directors.isEmpty ? 'owner' : 'director',
      ),
    );
    if (saved == true) _loadDirectors();
  }
}

// ===================================================================
// Owner / director form
// ===================================================================
class DirectorDialog extends StatefulWidget {
  const DirectorDialog({super.key, required this.merchantId, this.initial, this.defaultRole = 'director'});
  final String merchantId;
  final Map<String, dynamic>? initial;
  final String defaultRole;

  @override
  State<DirectorDialog> createState() => _DirectorDialogState();
}

class _DirectorDialogState extends State<DirectorDialog> {
  late final _name = TextEditingController(text: '${widget.initial?['full_name'] ?? ''}');
  late final _address = TextEditingController(text: '${widget.initial?['residential_address'] ?? ''}');
  late final _idNumber = TextEditingController(text: '${widget.initial?['id_number'] ?? ''}');
  late String _role = '${widget.initial?['role'] ?? widget.defaultRole}';
  late DateTime? _dob = DateTime.tryParse('${widget.initial?['date_of_birth'] ?? ''}');
  late String? _nationality = countries.contains(widget.initial?['nationality'])
      ? '${widget.initial?['nationality']}'
      : (widget.initial == null ? 'Nigeria' : null);
  late String? _idType = idTypes.contains(widget.initial?['id_type']) ? '${widget.initial?['id_type']}' : null;
  late String? _idDoc = widget.initial?['id_document'] as String?;
  late String? _selfie = widget.initial?['selfie'] as String?;
  late String? _signature = widget.initial?['signature'] as String?;
  final _sig = SignaturePadController();
  bool _busy = false;
  String? _error;

  Future<void> _upload(String kind, ValueChanged<String> on, {bool image = false}) async {
    setState(() => _busy = true);
    try {
      final p = await pickAndUpload(context, widget.merchantId, kind, imageOnly: image);
      if (p != null) on(p);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    final problems = <String>[
      if (_name.text.trim().length < 2) 'full legal name',
      if (_dob == null) 'date of birth',
      if (_nationality == null) 'nationality',
      if (_address.text.trim().isEmpty) 'residential address',
      if (_idType == null) 'ID type',
      if (_idDoc == null) 'ID document',
      if (_selfie == null) 'selfie',
      if (_signature == null && _sig.isEmpty) 'signature',
    ];
    if (problems.isNotEmpty) {
      setState(() => _error = 'Please add: ${problems.join(', ')}');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_sig.isEmpty) {
        final png = await _sig.toPng();
        if (png != null) _signature = await uploadBytes(widget.merchantId, 'signature', png, 'png');
      }
      await sb.rpc('sp_save_director', params: {
        'p_merchant': widget.merchantId,
        'p': {
          'id': widget.initial?['id'] ?? '',
          'full_name': _name.text.trim(),
          'role': _role,
          'date_of_birth': DateFormat('yyyy-MM-dd').format(_dob!),
          'nationality': _nationality,
          'residential_address': _address.text.trim(),
          'id_type': _idType,
          'id_number': _idNumber.text.trim(),
          'id_document': _idDoc ?? '',
          'selfie': _selfie ?? '',
          'signature': _signature ?? '',
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _fileRow(String title, String sub, String? path, VoidCallback onPick) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Icon(path != null ? Icons.check_circle_rounded : Icons.upload_file_rounded,
              color: path != null ? green : brand),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$title *', style: const TextStyle(color: ink, fontWeight: FontWeight.w700)),
              Text(path != null ? 'Uploaded' : sub, style: const TextStyle(color: soft, fontSize: 12.5)),
            ]),
          ),
          if (path != null) TextButton(onPressed: () => openPrivateFile(context, path), child: const Text('View')),
          OutlinedButton(onPressed: _busy ? null : onPick, child: Text(path != null ? 'Replace' : 'Upload')),
        ]),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.initial == null ? 'Add owner or director' : 'Edit ${widget.initial!['full_name']}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'owner', label: Text('Owner')),
                  ButtonSegment(value: 'director', label: Text('Director')),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() => _role = s.first),
              ),
              const SizedBox(height: 14),
              TextField(controller: _name, decoration: field('Full legal name *', icon: Icons.person_rounded,
                  helper: 'Exactly as on the ID')),
              const SizedBox(height: 12),
              InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _dob ?? DateTime(now.year - 30),
                    firstDate: DateTime(1920),
                    lastDate: DateTime(now.year - 18, now.month, now.day),
                  );
                  if (d != null) setState(() => _dob = d);
                },
                child: InputDecorator(
                  decoration: field('Date of birth *', icon: Icons.cake_rounded),
                  child: Text(_dob == null ? 'Choose a date' : DateFormat('d MMMM yyyy').format(_dob!),
                      style: TextStyle(color: _dob == null ? soft : ink)),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _nationality,
                isExpanded: true,
                items: [for (final c in countries) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() => _nationality = v),
                decoration: field('Nationality *', icon: Icons.public_rounded),
              ),
              const SizedBox(height: 12),
              TextField(controller: _address, maxLines: 2,
                  decoration: field('Residential address *', icon: Icons.home_rounded)),
              const SizedBox(height: 18),
              const Text('Government-issued ID', style: TextStyle(color: ink, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _idType,
                    isExpanded: true,
                    items: [for (final c in idTypes) DropdownMenuItem(value: c, child: Text(c))],
                    onChanged: (v) => setState(() => _idType = v),
                    decoration: field('ID type *'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _idNumber, decoration: field('ID number'))),
              ]),
              const SizedBox(height: 12),
              _fileRow('ID document', 'Clear photo or scan of the ID', _idDoc,
                  () => _upload('id', (p) => setState(() => _idDoc = p))),
              _fileRow('Selfie', 'A clear photo of the face, holding the ID if possible', _selfie,
                  () => _upload('selfie', (p) => setState(() => _selfie = p), image: true)),
              const SizedBox(height: 8),
              Row(children: [
                const Expanded(child: Text('Signature *', style: TextStyle(color: ink, fontWeight: FontWeight.w800))),
                if (_signature != null)
                  TextButton(onPressed: () => openPrivateFile(context, _signature!), child: const Text('View saved')),
                TextButton(onPressed: () => setState(_sig.clear), child: const Text('Clear')),
              ]),
              Text(_signature != null ? 'Sign again below to replace the saved signature.' : 'Sign in the box with your mouse or finger.',
                  style: const TextStyle(color: soft, fontSize: 12.5)),
              const SizedBox(height: 6),
              SignaturePad(controller: _sig, onChanged: () => setState(() {})),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: red)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          PrimaryButton('Save', _save, busy: _busy),
        ],
      );
}

// ===================================================================
// Signature pad
// ===================================================================
class SignaturePadController {
  final List<List<Offset>> strokes = [];
  Size size = const Size(520, 160);
  bool get isEmpty => strokes.every((s) => s.length < 2);
  void clear() => strokes.clear();

  Future<Uint8List?> toPng() async {
    if (isEmpty) return null;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _paint(canvas, strokes);
    final img = await rec.endRecording().toImage(size.width.round(), size.height.round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

void _paint(Canvas canvas, List<List<Offset>> strokes) {
  final p = Paint()
    ..color = ink
    ..strokeWidth = 2.6
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final s in strokes) {
    if (s.length < 2) continue;
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (final o in s.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, p);
  }
}

class SignaturePad extends StatefulWidget {
  const SignaturePad({super.key, required this.controller, this.onChanged});
  final SignaturePadController controller;
  final VoidCallback? onChanged;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
        widget.controller.size = Size(c.maxWidth, 160);
        return Container(
          height: 160,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: line, width: 1.4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: GestureDetector(
              onPanStart: (d) => setState(() => widget.controller.strokes.add([d.localPosition])),
              onPanUpdate: (d) => setState(() => widget.controller.strokes.last.add(d.localPosition)),
              onPanEnd: (_) => widget.onChanged?.call(),
              child: CustomPaint(
                painter: _SigPainter(widget.controller.strokes),
                size: Size(c.maxWidth, 160),
              ),
            ),
          ),
        );
      });
}

class _SigPainter extends CustomPainter {
  _SigPainter(this.strokes);
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) => _paint(canvas, strokes);

  @override
  bool shouldRepaint(covariant _SigPainter old) => true;
}
