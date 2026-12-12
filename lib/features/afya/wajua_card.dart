import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/brand.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import 'cards_screen.dart';

/// v0.66.6 "Je, wajua?" on Home: today's health tip (checked by the pharmacist),
/// another on tap, and a way to share it with customers on WhatsApp. × hides it
/// until tomorrow. Says nothing when there is no tip (or no network).
class WajuaCard extends StatefulWidget {
  const WajuaCard({super.key, required this.session});

  final Session session;

  @override
  State<WajuaCard> createState() => _WajuaCardState();
}

class _WajuaCardState extends State<WajuaCard> {
  static const _store = FlutterSecureStorage();
  static const _key = 'wajua.hidden';
  List<String> _tips = const [];
  int _i = 0;
  bool _hidden = true;

  String get _today {
    final d = DateTime.now();
    return '${d.year}-${d.month}-${d.day}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (await _store.read(key: _key) == _today) return;
    } catch (_) {}
    final kept = UiMemory.get<List<String>>('wajua.tips', const []);
    if (kept.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _tips = kept;
        _hidden = false;
      });
      return;
    }
    try {
      final r = await widget.session.api.get('afya/tips') as Map<String, dynamic>;
      final tips = ((r['tips'] as List?) ?? const []).map((t) => '${(t as Map)['text'] ?? ''}').where((t) => t.isNotEmpty).toList();
      UiMemory.set('wajua.tips', tips);
      if (!mounted || tips.isEmpty) return;
      setState(() {
        _tips = tips;
        _hidden = false;
      });
    } catch (_) {
      // No network: nothing to show.
    }
  }

  Future<void> _hide() async {
    setState(() => _hidden = true);
    try {
      await _store.write(key: _key, value: _today);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      child: _hidden || _tips.isEmpty
          ? const SizedBox(width: double.infinity)
          : Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
              decoration: BoxDecoration(color: const Color(0xFFFFFBF1), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFF3E2BC))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFFFFF2D6), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF8A5B00), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Je, wajua?').toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: Color(0xFF8A5B00))),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: Motion.of(context, Motion.fast),
                      child: Text(_tips[_i], key: ValueKey(_i), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 14, children: [
                      if (_tips.length > 1)
                        GestureDetector(
                          onTap: () => setState(() => _i = (_i + 1) % _tips.length),
                          child: Text('${tr('Kingine')} ↻', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: brandGreen)),
                        ),
                      GestureDetector(
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardsScreen(session: widget.session))),
                        child: Text(tr('Shiriki na wateja kwenye WhatsApp →'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: brandGreen)),
                      ),
                    ]),
                  ]),
                ),
                IconButton(
                  onPressed: _hide,
                  tooltip: tr('Ficha kwa leo'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18, color: mutedText),
                ),
              ]),
            ),
    );
  }
}
