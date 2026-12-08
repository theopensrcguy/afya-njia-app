import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/i18n.dart';

/// v0.59.17 "Dawa za cheti" on the phone's Mauzo (was web-only): for the chosen
/// day or range, how many prescription medicines went with a prescription, how
/// many with only a reason or nothing, who sold them, and which products still
/// carry a guessed prescription class.
class PrescriptionsCard extends StatefulWidget {
  const PrescriptionsCard({super.key, required this.api, required this.from, required this.to});

  final ApiClient api;
  final String from;
  final String to;

  @override
  State<PrescriptionsCard> createState() => _PrescriptionsCardState();
}

class _PrescriptionsCardState extends State<PrescriptionsCard> {
  Map<String, dynamic>? _d;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PrescriptionsCard old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.to != widget.to) _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.api.get('prescriptions/report', query: {'from': widget.from, 'to': widget.to}) as Map<String, dynamic>;
      if (mounted) setState(() => _d = d);
    } on ApiException {
      if (mounted) setState(() => _d = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return const SizedBox.shrink();
    final c = ((d['counts'] as Map?) ?? const {}).cast<String, dynamic>();
    final recorded = (c['recorded'] as num?)?.toInt() ?? 0;
    final override = (c['override'] as num?)?.toInt() ?? 0;
    final missing = (c['missing'] as num?)?.toInt() ?? 0;
    final total = recorded + override + missing;
    final toConfirm = (d['to_confirm'] as num?)?.toInt() ?? 0;
    if (total == 0 && toConfirm == 0) return const SizedBox.shrink();
    final without = ((d['without'] as List?) ?? const []).cast<Map<String, dynamic>>();
    const muted = Color(0xFF5B6F69);
    Widget stat(String label, int n, Color fg) => Expanded(
          child: Column(children: [
            Text('$n', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: fg)),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: muted)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(children: [
          Icon(Icons.description_outlined, color: Color(0xFF8A5300)),
          SizedBox(width: 10),
          Expanded(child: T('Dawa za cheti', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          stat(tr('Na cheti'), recorded, const Color(0xFF1F8A66)),
          stat(tr('Kwa sababu'), override, const Color(0xFF8A5300)),
          stat(tr('Bila chochote'), missing, const Color(0xFFC2412D)),
        ]),
        if (without.isNotEmpty) ...[
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(children: [
                Expanded(child: Text(tr('Zilizouzwa bila cheti: :n', {'n': without.length}), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              ]),
            ),
          ),
          if (_open)
            for (final w in without)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${w['product'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  if ((w['reason'] ?? '').toString().isNotEmpty) '${w['reason']}' else tr('hakuna sababu'),
                  '${w['seller'] ?? ''}',
                  '${w['receipt_number'] ?? ''}',
                ].where((x) => x.isNotEmpty).join(' · ')),
              ),
        ],
        if (toConfirm > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Bidhaa :n zina alama ya cheti iliyokisiwa: zithibitishe kwenye Hisa.', {'n': toConfirm}), style: const TextStyle(fontSize: 12, color: muted)),
          ),
      ]),
    );
  }
}
