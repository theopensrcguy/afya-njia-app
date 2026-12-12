import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';

/// v0.66 Kadi za WhatsApp: today's health question, a myth, a tip or an article,
/// as a status picture with the shop's name and number at the bottom.
///
/// Why: people read WhatsApp status every day. A useful health question with
/// "ask your pharmacist: Upendo Pharmacy, 0754…" brings questions, and people,
/// to the shop. Only posts the pharmacist has checked are offered.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.session});

  final Session session;

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  final _card = GlobalKey();
  List<Map<String, dynamic>> _posts = [];
  Map<String, dynamic> _shop = {};
  int _i = 0;
  bool _loading = true;
  String? _error;

  static const _kinds = {'swali': 'SWALI LA LEO', 'kweli': 'KWELI AU UONGO?', 'faq': 'SWALI NA JIBU', 'tip': 'KIDOKEZO CHA AFYA', 'makala': 'SOMA'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.session.api.get('afya/cards') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _posts = ((r['posts'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _shop = (r['shop'] as Map?)?.cast<String, dynamic>() ?? {};
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  String _head(Map<String, dynamic> p) => '${p['q'] ?? p['title'] ?? p['text'] ?? ''}';

  Future<void> _share(BuildContext button) async {
    final box = button.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final b = _card.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 3);   // 360 × 640 → 1080 × 1920, a status picture
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(data!.buffer.asUint8List(), mimeType: 'image/png', name: 'afya-${_posts[_i]['id']}.png')],
      text: 'afyanjia.saola.co.tz/afya',
      sharePositionOrigin: origin,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Kadi za WhatsApp'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : _posts.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr('Kadi zinakuja hivi karibuni: maswali na vidokezo vikishakaguliwa na mfamasia.'), textAlign: TextAlign.center),
                      ),
                    )
                  : Column(children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: 9 / 16,
                              child: FittedBox(
                                child: RepaintBoundary(key: _card, child: SizedBox(width: 360, height: 640, child: _cardView(_posts[_i]))),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 92,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _posts.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => Pressable(
                            onTap: () => setState(() => _i = i),
                            borderRadius: BorderRadius.circular(14),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 180,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: i == _i ? primarySoft : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: i == _i ? primaryStrong : const Color(0xFFDCE5E1)),
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr(_kinds[_posts[i]['kind']] ?? ''), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: mutedText)),
                                const SizedBox(height: 2),
                                Text(_head(_posts[i]), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                          child: Builder(
                            builder: (button) => FilledButton.icon(
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                              onPressed: () => _share(button),
                              icon: const Icon(Icons.share_rounded),
                              label: Text(tr('Shiriki'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ),
                    ]),
    );
  }

  /// The picture itself (drawn at 360 × 640, saved at 3×).
  Widget _cardView(Map<String, dynamic> p) {
    final kind = '${p['kind']}';
    final options = ((p['options'] as List?) ?? const []).map((e) => '$e').toList();
    final under = '${p['summary'] ?? p['a'] ?? ''}';
    return Container(
      color: const Color(0xFF14211D),
      child: Stack(children: [
        Positioned(right: -60, top: -60, child: Container(width: 200, height: 200, decoration: const BoxDecoration(color: brandGreen, shape: BoxShape.circle))),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 100, 28, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(_kinds[kind] ?? ''), style: const TextStyle(color: Color(0xFF9ED6C2), fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: .6)),
            const SizedBox(height: 14),
            Text(_head(p), maxLines: 7, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800, height: 1.25)),
            const SizedBox(height: 16),
            if (kind == 'swali')
              for (var i = 0; i < options.length; i++)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                  child: Text('${String.fromCharCode(65 + i)}.  ${options[i]}', style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
                )
            else if (kind == 'kweli')
              Row(children: [
                for (final o in [tr('Kweli'), tr('Uongo')]) ...[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                      child: Text(o, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  if (o == tr('Kweli')) const SizedBox(width: 8),
                ],
              ])
            else if (under.isNotEmpty)
              Text(under, maxLines: 7, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFC9DAD3), fontSize: 14, height: 1.4)),
            if (kind == 'swali' || kind == 'kweli') ...[
              const SizedBox(height: 12),
              Text(tr('Jibu lipo: afyanjia.saola.co.tz/afya'), style: const TextStyle(color: Color(0xFF9ED6C2), fontSize: 13, fontWeight: FontWeight.w700)),
            ],
            const Spacer(),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Una swali? Muulize mfamasia wako:'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: mutedText)),
                Text('${_shop['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Color(0xFF14211D))),
                Text([_shop['phone'], _shop['location']].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: brandGreen)),
              ]),
            ),
            const SizedBox(height: 8),
            Text('Afya Njia · ${tr('imekaguliwa na mfamasia')}', style: const TextStyle(color: mutedText, fontSize: 10)),
          ]),
        ),
      ]),
    );
  }
}
