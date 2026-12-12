import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'afya_qr.dart';
import 'api_client.dart';
import 'format.dart';
import 'i18n.dart';
import 'money.dart';
import 'net_image.dart';
import 'phone_field.dart';
import 'send_sheet.dart';
import 'smooth.dart';

/// v0.55 A receipt sent the way the customer can open it.
///
///   Picha    the receipt as a picture: opens on any smartphone, no link
///   PDF      the receipt as a PDF file (for an insurer, an accountant)
///   Kiungo   a link to the receipt page (30 days), as before
///
/// …then sent by WhatsApp, by SMS (always a short text receipt: a basic phone
/// can't open a picture or a link), printed (AirPrint / Android printing), or
/// to any app through the phone's own share sheet.
///
/// The picture and the PDF are drawn here on the phone from the receipt the
/// server sends (ReceiptData), so nothing extra downloads on a slow network.

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF5B6F69);

/// [receipt] when the caller already has it (a sale just made); otherwise it
/// comes with the link from GET sales/{id}/receipt-link.
///
/// [offline] (v0.56): a sale kept on the phone, not sent yet. No link exists,
/// so only the picture, PDF, SMS and print are offered; they need no internet.
Future<void> shareReceiptSheet(BuildContext context, {required ApiClient api, required int saleId, Map<String, dynamic>? receipt, String? phone, bool offline = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: const Color(0xFFF5F8F7),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _ReceiptSheet(api: api, saleId: saleId, receipt: receipt, phone: phone, offline: offline),
  );
}

class _ReceiptSheet extends StatefulWidget {
  const _ReceiptSheet({required this.api, required this.saleId, this.receipt, this.phone, this.offline = false});

  final ApiClient api;
  final int saleId;
  final Map<String, dynamic>? receipt;
  final String? phone;
  final bool offline;

  @override
  State<_ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<_ReceiptSheet> {
  late final _phone = TextEditingController(text: intlNumber(widget.phone) ?? '');
  final _paper = GlobalKey();
  late Map<String, dynamic>? _r = widget.receipt;
  String? _url;
  String? _error;
  String _format = 'image';
  String? _busy;

  @override
  void initState() {
    super.initState();
    if (!widget.offline) _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = (await widget.api.get('sales/${widget.saleId}/receipt-link') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _url = '${r['url']}';
        _r = (r['receipt'] as Map?)?.cast<String, dynamic>() ?? _r;
        if (_r == null) _error = tr('Seva hii bado haitumi risiti kama picha. Tumia Kiungo.');
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  String get _number => '${_r?['number'] ?? ''}';
  String get _fileBase => 'Risiti-${_number.isEmpty ? widget.saleId : _number}';

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// The receipt on screen, as a PNG (3× for sharp text when zoomed).
  Future<Uint8List> _png() async {
    final boundary = _paper.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// The same picture on a page as wide as the shop's paper roll (80 or 58 mm).
  Future<Uint8List> _pdf() async => _pdfOn(await _png(), _paperSize());

  Size _paperSize() => (_paper.currentContext!.findRenderObject() as RenderBox).size;

  /// v0.57.1 The receipt picture as a PDF, on [paper] when printing.
  ///
  /// Before, an 80 mm page was handed to whatever printer was chosen. On A4
  /// (iOS's paper when no printer is picked yet), the small page landed in the
  /// bottom-left corner, because a PDF page is measured from its bottom-left.
  /// Now a roll printer gets a page as wide as its roll, and a sheet printer
  /// (A4, Letter) gets the receipt at its real width, centred at the top.
  Future<Uint8List> _pdfOn(Uint8List png, Size size, {PdfPageFormat? paper}) async {
    final img = pw.MemoryImage(png);
    final shop = (_r?['shop'] as Map?) ?? const {};
    final mm = asInt(shop['paper'] ?? 80) == 58 ? 58.0 : 80.0;
    final ratio = size.height / size.width;
    final doc = pw.Document(title: _fileBase);

    // A roll is at most ~112 mm wide; anything wider is a sheet.
    if (paper == null || paper.width <= 112 * PdfPageFormat.mm) {
      final w = paper?.width ?? mm * PdfPageFormat.mm;
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat(w, w * ratio, marginAll: 0),
        build: (_) => pw.Image(img, fit: pw.BoxFit.contain),
      ));
    } else {
      final margin = 12 * PdfPageFormat.mm;
      final page = paper.copyWith(marginTop: margin, marginBottom: margin, marginLeft: margin, marginRight: margin);
      var w = mm * PdfPageFormat.mm;
      // A very long receipt shrinks to stay on one sheet.
      if (w * ratio > page.availableHeight) w = page.availableHeight / ratio;
      doc.addPage(pw.Page(
        pageFormat: page,
        build: (_) => pw.Align(
          alignment: pw.Alignment.topCenter,
          child: pw.SizedBox(width: w, height: w * ratio, child: pw.Image(img, fit: pw.BoxFit.fill)),
        ),
      ));
    }
    return doc.save();
  }

  /// v0.57 The dose stickers open as a page to print on the label printer (or A4).
  Future<void> _labels() async {
    setState(() => _busy = 'labels');
    try {
      final r = (await widget.api.get('sales/${widget.saleId}/labels-link') as Map).cast<String, dynamic>();
      await launchUrl(Uri.parse('${r['url']}'), mode: LaunchMode.externalApplication);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _go(String how, BuildContext tile) async {
    final r = _r;
    if (_busy != null) return;
    tick();
    // Where the iPad's share popover points: read now, before any wait.
    final origin = shareOrigin(tile);
    setState(() => _busy = how);
    try {
      final to = _phone.text;
      if (how == 'sms') {
        if (r == null) return;
        if (!await openSms(to, '${r['sms']}')) _toast(tr('SMS haikufunguka kwenye simu hii.'));
      } else if (how == 'print') {
        if (r == null) return;
        // The picture once; the page is laid out again for each paper chosen.
        final png = await _png();
        final size = _paperSize();
        await Printing.layoutPdf(name: _fileBase, onLayout: (paper) => _pdfOn(png, size, paper: paper));
      } else if (_format == 'link') {
        final url = _url;
        if (url == null) return;
        // The receipt as text (readable in the chat itself) and its page.
        final text = r != null ? '${r['sms']}\n\n$url' : '${tr('Risiti yako :r', {'r': _number})}. ${tr('Asante kwa kununua.')}\n$url';
        if (how == 'wa') {
          if (!await openWhatsApp(to, text)) _toast(tr('WhatsApp haikufunguka kwenye simu hii.'));
        } else {
          await SharePlus.instance.share(ShareParams(text: text, subject: tr('Risiti :r', {'r': _number}), sharePositionOrigin: origin));
        }
      } else {
        if (r == null) return;
        // A picture or PDF can't be pushed into one WhatsApp chat by a link: the
        // phone's share sheet opens with WhatsApp in it (and every other app).
        final pdf = _format == 'pdf';
        final bytes = pdf ? await _pdf() : await _png();
        final name = '$_fileBase.${pdf ? 'pdf' : 'png'}';
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: pdf ? 'application/pdf' : 'image/png', name: name)],
          fileNameOverrides: [name],
          subject: tr('Risiti :r', {'r': _number}),
          sharePositionOrigin: origin,
        ));
      }
    } catch (e) {
      if (mounted) _toast(tr('Haikuweza kutuma: :e', {'e': '$e'}));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final file = _format != 'link';
    final ready = file ? r != null : _url != null;
    final sms = r == null ? 1 : smsParts('${r['sms']}');
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .92),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('Shiriki risiti :r', {'r': _number}), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
              if (r != null)
                Text([formatTsh(asInt(r['total'])), if (r['customer'] != null) '${r['customer']}'].join(' · '), style: const TextStyle(fontSize: 12.5, color: _muted)),
              const SizedBox(height: 12),
              SlidingSegments<String>(
                values: widget.offline ? const ['image', 'pdf'] : const ['image', 'pdf', 'link'],
                labels: [tr('Picha'), 'PDF', if (!widget.offline) tr('Kiungo')],
                selected: _format,
                onChanged: (f) => setState(() => _format = f),
              ),
              const SizedBox(height: 12),
              // The receipt as it will look; this is also what becomes the picture and the PDF.
              Container(
                constraints: const BoxConstraints(maxHeight: 300),
                decoration: BoxDecoration(color: const Color(0xFFE8EEEC), borderRadius: BorderRadius.circular(16)),
                child: r == null
                    ? SizedBox(height: 180, child: _error == null ? const LoadingFrame(radius: 16) : Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _muted)))))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Center(child: RepaintBoundary(key: _paper, child: ReceiptPaper(receipt: r))),
                      ),
              ),
              const SizedBox(height: 12),
              PhoneField(controller: _phone, label: tr('Namba ya mteja (si lazima)'), fillColor: Colors.white),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: .78,
                children: [
                  ShareTile(
                    icon: Icons.chat_rounded,
                    color: const Color(0xFF1FA855),
                    label: 'WhatsApp',
                    hint: file ? tr('chagua WhatsApp') : tr('na kiungo'),
                    busy: _busy == 'wa',
                    onTap: ready ? (c) => _go('wa', c) : (_) {},
                  ),
                  ShareTile(
                    icon: Icons.sms_outlined,
                    color: const Color(0xFF2F6FD0),
                    label: 'SMS',
                    hint: sms > 1 ? tr('ujumbe :n', {'n': sms}) : tr('bila intaneti'),
                    busy: _busy == 'sms',
                    onTap: r != null ? (c) => _go('sms', c) : (_) {},
                  ),
                  ShareTile(
                    icon: Icons.print_rounded,
                    color: _ink,
                    label: tr('Chapisha'),
                    busy: _busy == 'print',
                    onTap: r != null ? (c) => _go('print', c) : (_) {},
                  ),
                  ShareTile(
                    icon: Icons.ios_share_rounded,
                    color: _ink,
                    label: tr('Nyingine'),
                    hint: file ? (_format == 'pdf' ? 'PDF' : tr('picha')) : tr('kiungo'),
                    busy: _busy == 'more',
                    onTap: ready ? (c) => _go('more', c) : (_) {},
                  ),
                  // v0.57 one sticker per medicine with its dose, for the box (58 × 40 mm)
                  if (!widget.offline && r != null && ((r['items'] as List?) ?? const []).any((i) => (i as Map)['dose'] != null))
                    ShareTile(
                      icon: Icons.label_outline_rounded,
                      color: const Color(0xFF8A5300),
                      label: tr('Lebo'),
                      hint: tr('za dawa'),
                      busy: _busy == 'labels',
                      onTap: (_) => _labels(),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                file
                    ? tr('Picha na PDF zinatengenezwa kwenye simu. SMS inatuma risiti fupi ya maandishi kwa simu yoyote.')
                    : tr('Kiungo kinafanya kazi kwa siku 30. SMS inatuma risiti fupi ya maandishi kwa simu yoyote.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The receipt drawn for a picture: white paper, the shop's details and the
/// Lipa numbers, the lines and totals. Fixed width so every picture matches.
class ReceiptPaper extends StatelessWidget {
  const ReceiptPaper({super.key, required this.receipt});

  final Map<String, dynamic> receipt;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final shop = ((r['shop'] as Map?) ?? const {}).cast<String, dynamic>();
    final narrow = asInt(shop['paper'] ?? 80) == 58;
    const base = TextStyle(fontSize: 11.5, color: Color(0xFF111111), height: 1.35);
    final bold = base.copyWith(fontWeight: FontWeight.w800);
    const small = TextStyle(fontSize: 10.5, color: Color(0xFF444444), height: 1.35);
    Widget line(String a, String b, {TextStyle style = base}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(a, style: style)),
            const SizedBox(width: 8),
            Text(b, style: style),
          ]),
        );
    Widget center(String t, [TextStyle style = small]) => Text(t, textAlign: TextAlign.center, style: style);
    const dash = Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, color: Color(0xFFB9C6C1)));
    final logo = '${shop['logo_url'] ?? ''}';
    final nums = ((shop['pay_numbers'] as List?) ?? const []).cast<Map>().where((n) => '${n['number'] ?? ''}'.isNotEmpty).toList();
    final items = ((r['items'] as List?) ?? const []).cast<Map>();
    final payments = ((r['payments'] as List?) ?? const []).cast<Map>();
    final discount = asInt(r['discount'] ?? 0);

    return Container(
      width: narrow ? 220 : 280,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      color: Colors.white,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (r['voided'] == true)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(border: Border.all(color: const Color(0xFFC2412D), width: 2), borderRadius: BorderRadius.circular(6)),
            child: center(tr('IMEFUTWA'), const TextStyle(color: Color(0xFFC2412D), fontWeight: FontWeight.w900)),
          ),
        if (logo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: SizedBox(height: 44, child: NetImage(logo, fit: BoxFit.contain, fallback: const SizedBox.shrink()))),
        center('${shop['name'] ?? ''}', bold.copyWith(fontSize: 14)),
        if ('${shop['location'] ?? ''}'.isNotEmpty) center('${shop['location']}'),
        if ('${shop['phone'] ?? ''}'.isNotEmpty) center('${tr('Simu')} ${shop['phone']}'),
        if ('${shop['tin'] ?? ''}'.isNotEmpty) center('TIN ${shop['tin']}'),
        dash,
        line('${r['number'] ?? ''}', '${r['date'] ?? ''}', style: small),
        if (r['customer'] != null) Text(tr('Mteja: :name', {'name': r['customer']}), style: small),
        dash,
        for (final i in items) ...[
          line('${i['name']} · ${i['qty']} ${i['unit']}', groupDigits(asInt(i['total']))),
          // v0.57 how to take it
          if (i['dose'] != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Text('${i['dose']}', style: bold.copyWith(fontSize: 10.5)),
            ),
        ],
        dash,
        if (discount > 0) line(tr('Punguzo'), '-${groupDigits(discount)}'),
        line(tr('Jumla'), formatTsh(asInt(r['total'])), style: bold.copyWith(fontSize: 13.5)),
        for (final p in payments) line('${p['label']}', groupDigits(asInt(p['amount'])), style: small),
        if (nums.isNotEmpty) ...[
          dash,
          center(tr('Lipa kwa:')),
          for (final n in nums) center('${n['name']} ${n['number']}', bold),
        ],
        dash,
        if (r['seller'] != null) center(tr('Umehudumiwa na :name', {'name': r['seller']})),
        center('${shop['footer'] ?? tr('Asante!')}', base),
        // v0.66 one health line a day, and the QR to the Afya pages
        if ('${shop['tip'] ?? ''}'.isNotEmpty) ...[
          dash,
          Row(children: [
            AfyaQr(size: narrow ? 46 : 54),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${shop['tip']}', style: bold.copyWith(fontSize: 10.5)),
                Text('${tr('Maswali ya afya:')} ${shop['tip_url'] ?? ''}', style: small.copyWith(fontSize: 9.5)),
              ]),
            ),
          ]),
        ],
      ]),
    );
  }
}


/// v0.56 A receipt for a sale kept on the phone (not sent yet), in the same
/// shape the server sends (ReceiptData), so it draws, prints and goes by SMS
/// with no network. Its number is the phone's own (M-0007) until it's sent.
Map<String, dynamic> localReceipt({
  required Map<String, dynamic> shop,
  required String ref,
  required List<Map<String, dynamic>> items,
  required int discount,
  required int total,
  required List<Map<String, dynamic>> payments,
  String? seller,
  String? customer,
}) {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final d = <String, dynamic>{
    'shop': shop,
    'number': ref,
    'date': '${two(now.day)}/${two(now.month)}/${now.year} ${two(now.hour)}:${two(now.minute)}',
    'items': items,
    'discount': discount,
    'total': total,
    'payments': payments,
    'seller': shop['show_seller'] == false ? null : seller,
    'customer': customer,
    'voided': false,
  };
  // The same short text the server writes: no link, plain letters (cheap SMS).
  final lines = <String>[
    '${shop['name'] ?? ''}',
    '${tr('Risiti :r', {'r': ref})}, ${d['date']}',
    for (final i in items.take(6)) ...[
      '${i['name']} ${i['qty']} ${i['unit']} ${groupDigits(asInt(i['total']))}',
      if (i['dose'] != null) '  ${i['dose']}',
    ],
    if (items.length > 6) tr('na bidhaa nyingine :n', {'n': items.length - 6}),
    if (discount > 0) '${tr('Punguzo')} -${groupDigits(discount)}',
    '${tr('Jumla')} TSh ${groupDigits(total)}',
    payments.map((p) => '${p['label']} ${groupDigits(asInt(p['amount']))}').join(', '),
    for (final n in ((shop['pay_numbers'] as List?) ?? const []).cast<Map>()) '${tr('Lipa kwa:')} ${n['name']} ${n['number']}',
    if ('${shop['phone'] ?? ''}'.isNotEmpty) '${tr('Simu')} ${shop['phone']}',
    '${shop['footer'] ?? ''}'.isNotEmpty ? '${shop['footer']}' : tr('Asante!'),
  ];
  return d..['sms'] = lines.where((l) => l.trim().isNotEmpty).join('\n');
}
