import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'phone_field.dart';
import 'smooth.dart';

/// v0.55 Sending a written message (an order to a supplier, a note to a
/// customer) the way the other person can receive it:
///   WhatsApp   for most people
///   SMS        for a supplier or customer with no WhatsApp, or no internet:
///              opens the phone's own Messages with the text and number filled
///   Nakili     copy, to paste anywhere
///   Nyingine   the phone's own share sheet (Telegram, email, Bluetooth…)

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF5B6F69);

/// "+255 712…" / "0712…" / "712…" → "255712345678"; null when it isn't a number.
String? intlNumber(String? phone) {
  final d = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (d.isEmpty) return null;
  if (d.startsWith('0')) return '255${d.substring(1)}';
  if (d.length == 9) return '255$d';
  return d;
}

/// How many SMS a text costs: 160 letters for one, 153 each when split, and
/// 70 / 67 once it holds a letter plain SMS can't carry (an emoji, "·").
int smsParts(String text) {
  final plain = RegExp(r'''^[\n\r A-Za-z0-9@£$¥èéùìòÇØøÅå_^{}\\\[~\]|€ÆæßÉ!"#¤%&'()*+,\-./:;<=>?¡ÄÖÑÜ§¿äöñüà]*$''').hasMatch(text);
  final one = plain ? 160 : 70;
  final many = plain ? 153 : 67;
  return text.length <= one ? 1 : (text.length / many).ceil();
}

/// Opens Messages with [text] for [to] (or no number: the person picks).
/// "?&body=" is read by both iPhone and Android.
Future<bool> openSms(String? to, String text) {
  final n = intlNumber(to);
  return launchUrl(Uri.parse('sms:${n == null ? '' : '+$n'}?&body=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
}

Future<bool> openWhatsApp(String? to, String text) =>
    launchUrl(Uri.parse('https://wa.me/${intlNumber(to) ?? ''}?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);

/// Where the share popover points on an iPad (required there, or it can't open).
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The sheet: the message as it will be read, an optional number, and the ways to send it.
Future<void> sendMessageSheet(BuildContext context, {required String title, String? subtitle, required String text, String? phone}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: const Color(0xFFF5F8F7),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _SendSheet(title: title, subtitle: subtitle, text: text, phone: phone),
  );
}

class _SendSheet extends StatefulWidget {
  const _SendSheet({required this.title, this.subtitle, required this.text, this.phone});

  final String title;
  final String? subtitle;
  final String text;
  final String? phone;

  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  late final _phone = TextEditingController(text: intlNumber(widget.phone) ?? '');

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _go(String how, BuildContext tile) async {
    tick();
    final to = _phone.text;
    final origin = shareOrigin(tile);
    switch (how) {
      case 'wa':
        if (!await openWhatsApp(to, widget.text)) {
          await Clipboard.setData(ClipboardData(text: widget.text));
          if (mounted) _toast(tr('WhatsApp haikufunguka. Ujumbe umenakiliwa: ubandike mwenyewe.'));
        }
      case 'sms':
        if (!await openSms(to, widget.text)) {
          await Clipboard.setData(ClipboardData(text: widget.text));
          if (mounted) _toast(tr('SMS haikufunguka. Ujumbe umenakiliwa: ubandike mwenyewe.'));
        }
      case 'copy':
        await Clipboard.setData(ClipboardData(text: widget.text));
        if (mounted) _toast(tr('Ujumbe umenakiliwa.'));
      default:
        await SharePlus.instance.share(ShareParams(text: widget.text, subject: widget.title, sharePositionOrigin: origin));
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = smsParts(widget.text);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .9),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
              if (widget.subtitle != null) Text(widget.subtitle!, style: const TextStyle(fontSize: 12.5, color: _muted)),
              const SizedBox(height: 12),
              PhoneField(controller: _phone, label: tr('Namba ya kutuma (si lazima)'), fillColor: Colors.white),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFDCF5DE), borderRadius: BorderRadius.circular(14)),
                child: SingleChildScrollView(child: Text(widget.text, style: const TextStyle(fontSize: 13.5, color: _ink, height: 1.35))),
              ),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: .82,
                children: [
                  ShareTile(icon: Icons.chat_rounded, color: const Color(0xFF1FA855), label: 'WhatsApp', onTap: (c) => _go('wa', c)),
                  ShareTile(icon: Icons.sms_outlined, color: const Color(0xFF2F6FD0), label: 'SMS', hint: parts > 1 ? tr('ujumbe :n', {'n': parts}) : null, onTap: (c) => _go('sms', c)),
                  ShareTile(icon: Icons.copy_rounded, color: _ink, label: tr('Nakili'), onTap: (c) => _go('copy', c)),
                  ShareTile(icon: Icons.ios_share_rounded, color: _ink, label: tr('Nyingine'), onTap: (c) => _go('more', c)),
                ],
              ),
              const SizedBox(height: 6),
              Text(tr('SMS inafika hata kwa simu isiyo na intaneti wala WhatsApp.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _muted)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One way to send: an icon in a soft square, the name, and a small hint.
class ShareTile extends StatelessWidget {
  const ShareTile({super.key, required this.icon, required this.color, required this.label, this.hint, required this.onTap, this.busy = false});

  final IconData icon;
  final Color color;
  final String label;
  final String? hint;
  final bool busy;

  /// Gets the tile's own context, so the iPad's share popover points at it.
  final void Function(BuildContext tile) onTap;

  @override
  Widget build(BuildContext context) => Builder(
        builder: (tile) => Pressable(
          onTap: busy ? null : () => onTap(tile),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFDCE5E1))),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                child: busy
                    ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: color))
                    : Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 6),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _ink)),
              if (hint != null) Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: _muted)),
            ]),
          ),
        ),
      );
}
