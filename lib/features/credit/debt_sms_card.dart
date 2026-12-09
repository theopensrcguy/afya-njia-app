import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';

/// v0.59.17 "SMS za kukumbusha deni" on the phone's Madeni (was web-only).
/// The owner switches it and chooses after how many days; whoever approves
/// credit sees who is due next, an example message, and can leave someone out.
class DebtSmsCard extends StatefulWidget {
  const DebtSmsCard({super.key, required this.api});

  final ApiClient api;

  @override
  State<DebtSmsCard> createState() => _DebtSmsCardState();
}

class _DebtSmsCardState extends State<DebtSmsCard> {
  Map<String, dynamic>? _d;
  bool _busy = false;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.api.get('debt-sms') as Map<String, dynamic>;
      if (mounted) setState(() => _d = d);
    } on ApiException {
      // An older server or no permission: the card stays hidden.
    }
  }

  Future<void> _set(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    try {
      await widget.api.patch('settings', body);
      await _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leaveOut(Map<String, dynamic> r) async {
    try {
      await widget.api.patch('customers/${r['customer_id']}', {'debt_sms_off': true});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Hatatumiwa SMS za deni.'))));
      _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return const SizedBox.shrink();
    final on = d['on'] == true;
    final may = d['may_switch'] == true;
    final days = (d['days'] as num?)?.toInt() ?? 30;
    final due = ((d['due'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final dueCount = (d['due_count'] as num?)?.toInt() ?? due.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.sms_outlined, color: Color(0xFF0E3B31)),
          const SizedBox(width: 10),
          const Expanded(child: T('SMS za kukumbusha deni', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          if (may)
            Switch(value: on, onChanged: _busy ? null : (v) => _set({'debt_sms_on': v}))
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: on ? const Color(0xFFE7F6EF) : const Color(0xFFEEF3F1), borderRadius: BorderRadius.circular(99)),
              child: T(on ? 'Zimewashwa' : 'Zimezimwa', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? const Color(0xFF1F8A66) : const Color(0xFF5B6F69))),
            ),
        ]),
        const SizedBox(height: 4),
        const T('Kila asubuhi saa 4: mteja mwenye simu ambaye deni lake limekaa muda uliochagua tangu malipo yake ya mwisho anapata SMS moja, si zaidi ya moja kwa wiki. Inataja duka na kiasi tu, si dawa.',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6F69))),
        if (may) ...[
          const SizedBox(height: 10),
          // v0.59.19 a Wrap, not a Row: three chips plus the label didn't fit a narrow phone
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Padding(padding: EdgeInsets.only(right: 2), child: T('Baada ya', style: TextStyle(fontSize: 13))),
            for (final n in const [14, 30, 60])
              ChoiceChip(
                label: Text(tr('siku :n', {'n': n})),
                selected: days == n,
                visualDensity: VisualDensity.compact,
                onSelected: _busy ? null : (_) => _set({'debt_sms_days': n}),
              ),
          ]),
        ] else
          const Padding(padding: EdgeInsets.only(top: 6), child: T('Mmiliki ndiye anayewasha au kuzima.', style: TextStyle(fontSize: 12, color: Color(0xFF5B6F69)))),
        const SizedBox(height: 6),
        if (dueCount == 0)
          const T('Hakuna anayefikia muda huo sasa.', style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6F69)))
        else ...[
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(
                  child: Text(on ? tr('Watakaotumiwa asubuhi ijayo: :n', {'n': dueCount}) : tr('Wangetumiwa kama ingewashwa: :n', {'n': dueCount}),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              ]),
            ),
          ),
          if (_open) ...[
            for (final r in due)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(tr('TSh :a tangu :d', {'a': formatTsh(asInt(r['owes'])).replaceFirst('TSh ', ''), 'd': '${r['since'] ?? ''}'})),
                trailing: TextButton(onPressed: () => _leaveOut(r), child: const T('Usimtumie')),
              ),
            if ((d['example'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${tr('Mfano:')} “${d['example']}”', style: const TextStyle(fontSize: 12, color: Color(0xFF5B6F69))),
              ),
          ],
        ],
      ]),
    );
  }
}
