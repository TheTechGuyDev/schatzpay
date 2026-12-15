import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

const deep = Color(0xFF3F14B8);
const brand = Color(0xFF5B21D6);
const ink = Color(0xFF16112B);
const soft = Color(0xFF6B6680);
const line = Color(0xFFE6E1F2);
const pageBg = Color(0xFFF6F4FB);
const tint = Color(0xFFF1ECFC);
const green = Color(0xFF16A34A);
const red = Color(0xFFD32F2F);

void toast(BuildContext context, String t, {bool error = false}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t), backgroundColor: error ? red : brand));

void copy(BuildContext context, String text, [String what = 'Copied']) {
  Clipboard.setData(ClipboardData(text: text));
  toast(context, what);
}

class CardBox extends StatelessWidget {
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(20)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: line),
        ),
        child: child,
      );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.sub, this.action});
  final String title;
  final String? sub;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w800)),
              if (sub != null) ...[
                const SizedBox(height: 4),
                Text(sub!, style: const TextStyle(color: soft, fontSize: 14)),
              ],
            ]),
          ),
          if (action != null) action!,
        ]),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = switch (status) {
      'success' => (const Color(0xFFE7F7EE), green, 'Successful'),
      'approved' => (const Color(0xFFE7F7EE), green, 'Approved'),
      'pending' => (const Color(0xFFFFF4DB), const Color(0xFF9A6700), 'Pending'),
      'refunded' => (tint, brand, 'Refunded'),
      'partially_refunded' => (tint, brand, 'Part refunded'),
      'expired' => (const Color(0xFFF1F1F4), soft, 'Expired'),
      'suspended' => (const Color(0xFFFDECEC), red, 'Suspended'),
      'rejected' => (const Color(0xFFFDECEC), red, 'Rejected'),
      'Main admin' => (tint, brand, 'Main admin'),
      'Reviewer' => (const Color(0xFFE7F0FE), const Color(0xFF1D4ED8), 'Reviewer'),
      'Finance' => (const Color(0xFFE7F7EE), green, 'Finance'),
      'Support' => (const Color(0xFFFFF4DB), const Color(0xFF9A6700), 'Support'),
      'Admin' => (const Color(0xFFF1F1F4), ink, 'Admin'),
      'ai' => (tint, brand, 'AI'),
      'waiting' => (const Color(0xFFFFF4DB), const Color(0xFF9A6700), 'Waiting'),
      'answering' => (const Color(0xFFE7F7EE), green, 'Answering'),
      'resolved' => (const Color(0xFFE7F7EE), green, 'Resolved'),
      'closed' => (const Color(0xFFF1F1F4), soft, 'Closed'),
      _ => (const Color(0xFFFDECEC), red, status.isEmpty ? '-' : status[0].toUpperCase() + status.substring(1)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

InputDecoration field(String label, {String? hint, IconData? icon, String? helper}) => InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      prefixIcon: icon == null ? null : Icon(icon, color: brand),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: line, width: 1.4)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: brand, width: 1.8)),
    );

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, this.onTap, {super.key, this.busy = false, this.icon, this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool busy;
  final IconData? icon;
  final bool danger;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: danger ? red : brand,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 8)],
                Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.sub, {super.key});
  final IconData icon;
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Column(children: [
            Container(
              width: 70,
              height: 70,
              decoration: const BoxDecoration(color: tint, shape: BoxShape.circle),
              child: Icon(icon, color: brand, size: 34),
            ),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(sub, textAlign: TextAlign.center, style: const TextStyle(color: soft)),
          ]),
        ),
      );
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'Continue', bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: danger ? red : brand),
            child: Text(ok),
          ),
        ],
      ),
    ) ??
    false;

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.light = false, this.size = 34});
  final bool light;
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('assets/logo.png', width: size, height: size),
        const SizedBox(width: 8),
        Text('SchatzPay',
            style: TextStyle(
                color: light ? Colors.white : ink, fontSize: size * 0.68, fontWeight: FontWeight.w800)),
      ]);
}

/// The Schatz coin icon (same as in SchatzApp).
const IconData kSchatzIcon = IconData(0xe900, fontFamily: 'Icomoon');

/// An amount in Schatz with the Schatz icon, e.g. [S] 1,250.50
class SfzAmount extends StatelessWidget {
  const SfzAmount(this.value, {super.key, this.style, this.hidden = false});
  final num? value;
  final TextStyle? style;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final st = DefaultTextStyle.of(context).style.merge(style);
    final size = (st.fontSize ?? 14) * 0.95;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(kSchatzIcon, size: size, color: st.color),
      SizedBox(width: size * 0.25),
      Text(hidden ? '•••••' : NumberFormat('#,##0.##').format(value ?? 0), style: st),
    ]);
  }
}
