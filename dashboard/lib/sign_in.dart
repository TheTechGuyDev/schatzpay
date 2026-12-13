import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'auth.dart';
import 'ui.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.onSignedIn});
  final VoidCallback onSignedIn;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  bool _codeMode = false;
  String? _qr;
  String? _qrId;
  String? _qrSecret;
  String? _error;
  Timer? _poll;
  Timer? _refresh;
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _newQr();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _newQr() async {
    _poll?.cancel();
    _refresh?.cancel();
    setState(() {
      _qr = null;
      _error = null;
    });
    try {
      final q = await DashAuth.createQr();
      if (!mounted) return;
      setState(() {
        _qr = q.qr;
        _qrId = q.id;
        _qrSecret = q.secret;
      });
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
      _refresh = Timer(q.expires.difference(DateTime.now()), _newQr);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _tick() async {
    if (_qrId == null || _codeMode) return;
    final st = await DashAuth.poll(_qrId!, _qrSecret!);
    if (!mounted) return;
    if (st == 'approved') {
      _poll?.cancel();
      widget.onSignedIn();
    } else if (st == 'expired' || st == 'used') {
      _newQr();
    } else if (st == 'rejected') {
      _poll?.cancel();
      setState(() => _error = 'The request was declined on your phone.');
    } else if (st == 'device_limit') {
      _poll?.cancel();
      setState(() => _error = 'You have too many linked devices. Log one out in SchatzApp, then try again.');
    }
  }

  Future<void> _codeLogin() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await DashAuth.codeLogin(_phone.text.trim(), _code.text.trim());
      if (mounted) widget.onSignedIn();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 820;
    return Scaffold(
      backgroundColor: const Color(0xFF4A1FC4),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(children: [
              const BrandMark(light: true, size: 44),
              const SizedBox(height: 6),
              Text('Merchant Dashboard',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 16)),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: _steps()),
                        const SizedBox(width: 30),
                        _right(),
                      ])
                    : Column(children: [_right(), const SizedBox(height: 24), _steps()]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _steps() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Sign in with SchatzApp',
            style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        for (final (i, t) in [
          'Open SchatzApp on your phone',
          'Go to Settings > Link Device',
          _codeMode ? 'Tap "Link with code" and type the code here' : 'Scan this QR code',
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              CircleAvatar(
                  radius: 14,
                  backgroundColor: tint,
                  child: Text('${i + 1}', style: const TextStyle(color: brand, fontWeight: FontWeight.w800))),
              const SizedBox(width: 12),
              Expanded(child: Text(t, style: const TextStyle(color: ink, fontSize: 15.5))),
            ]),
          ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(14)),
          child: const Row(children: [
            Icon(Icons.info_outline_rounded, color: brand),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'The dashboard is for SchatzApp accounts on the Merchant plan, and for team members the owner added.',
                style: TextStyle(color: ink, fontSize: 13.5),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => setState(() {
            _codeMode = !_codeMode;
            _error = null;
          }),
          child: Text(_codeMode ? 'Use a QR code instead' : 'Link with phone number instead'),
        ),
      ]);

  Widget _right() => SizedBox(
        width: 300,
        child: _codeMode
            ? Column(children: [
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: field('Phone number', hint: '+2348012345678', icon: Icons.phone_rounded),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
                  decoration: field('Code from SchatzApp', icon: Icons.pin_rounded),
                  onSubmitted: (_) => _codeLogin(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: red)),
                ],
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: PrimaryButton('Sign in', _codeLogin, busy: _busy)),
              ])
            : Column(children: [
                Container(
                  width: 270,
                  height: 270,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: line, width: 2),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: _qr == null
                      ? Center(
                          child: _error != null
                              ? Column(mainAxisSize: MainAxisSize.min, children: [
                                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: red)),
                                  const SizedBox(height: 10),
                                  TextButton(onPressed: _newQr, child: const Text('Try again')),
                                ])
                              : const CircularProgressIndicator(color: brand))
                      : QrImageView(
                          data: _qr!,
                          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: deep),
                          dataModuleStyle: const QrDataModuleStyle(color: ink),
                          embeddedImage: const AssetImage('assets/logo.png'),
                          embeddedImageStyle: const QrEmbeddedImageStyle(size: Size(44, 44)),
                        ),
                ),
                if (_qr != null && _error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: red)),
                  TextButton(onPressed: _newQr, child: const Text('New QR code')),
                ],
              ]),
      );
}
