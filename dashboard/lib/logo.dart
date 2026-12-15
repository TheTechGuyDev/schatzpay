import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'data.dart';
import 'ui.dart';

/// A business logo, or its first letter when there is none (or it can't load).
/// Logos from other websites load even when those sites block embedding.
class MerchantLogo extends StatelessWidget {
  const MerchantLogo({super.key, required this.url, required this.name, this.size = 40});
  final String? url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(size * 0.28)),
      child: Text(name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
          style: TextStyle(color: brand, fontWeight: FontWeight.w800, fontSize: size * 0.42)),
    );
    final u = (url ?? '').trim();
    if (u.isEmpty) return letter;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.network(u,
          width: size,
          height: size,
          fit: BoxFit.cover,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          errorBuilder: (_, _, _) => letter),
    );
  }
}

/// Logo: upload a PNG / JPG / JPEG, or paste a link. Fills [controller]
/// with the logo's address; the form's own Save stores it.
class LogoField extends StatefulWidget {
  const LogoField({super.key, required this.controller, required this.folder, required this.name});
  final TextEditingController controller;
  final String folder; // merchant id, or "u-<user id>" for a new business
  final String name;

  @override
  State<LogoField> createState() => _LogoFieldState();
}

class _LogoFieldState extends State<LogoField> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _upload() async {
    final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg']);
    if (res.isEmpty) return;
    final f = res.first;
    final ext = f.name.split('.').last.toLowerCase();
    if (!['png', 'jpg', 'jpeg'].contains(ext)) {
      if (mounted) toast(context, 'Choose a PNG, JPG or JPEG image', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) throw 'The logo must be 2 MB or smaller';
      final url = await Repo.uploadLogo(widget.folder, bytes, ext);
      widget.controller.text = url;
      if (mounted) toast(context, 'Logo uploaded. Save to keep it.');
    } catch (e) {
      if (mounted) toast(context, e is String ? e : errText(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        MerchantLogo(url: widget.controller.text, name: widget.name, size: 56),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: widget.controller,
            decoration: field('Logo (upload, or paste a link)', icon: Icons.image_rounded, hint: 'https://…/logo.png'),
          ),
        ),
        const SizedBox(width: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : _upload,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.upload_rounded, size: 18),
          label: const Text('Upload'),
        ),
      ]);
}
