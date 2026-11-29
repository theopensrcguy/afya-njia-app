import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';

/// v0.53 Lipa msambazaji: what this supplier is still owed for deliveries
/// taken on credit ("Ulilipa vipi? → Deni"), paying it off, and the last
/// payments (each can be undone with a reason). GET suppliers/{id}/account.
/// Shown to whoever records money going out and sees costs.
class SupplierOwedCard extends StatefulWidget {
  const SupplierOwedCard({super.key, required this.session, required this.supplierId, required this.name});

  final Session session;
  final int supplierId;
  final String name;

  static bool allowed(Session s) => s.user!.can(Perm.recordExpenses) && s.user!.can(Perm.viewCosts);

  @override
  State<SupplierOwedCard> createState() => _SupplierOwedCardState();
}

class _SupplierOwedCardState extends State<SupplierOwedCard> {
  Map<String, dynamic>? _acc;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = (await widget.session.api.get('suppliers/${widget.supplierId}/account') as Map).cast<String, dynamic>();
      if (mounted) setState(() => _acc = r);
    } on ApiException {
      // quiet: the rest of the page still works
    }
  }

  static String methodLabel(String m) => switch (m) { 'mobile' => tr('Simu'), 'bank' => tr('Benki'), _ => tr('Taslimu') };

  Future<void> _pay() async {
    final owed = asInt(_acc?['owed'] ?? 0);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _PaySheet(api: widget.session.api, supplierId: widget.supplierId, name: widget.name, owed: owed),
    );
    if (ok == true) {
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Malipo yamehifadhiwa.'))));
    }
  }

  Future<void> _void(Map<String, dynamic> p) async {
    final reason = await askText(context, title: tr('Futa malipo haya?'), message: tr('Kiasi chake kitarudi kwenye deni la msambazaji.'),
        label: tr('Sababu'), confirm: tr('Futa malipo'), danger: true, required: true);
    if (reason == null || reason.isEmpty || !mounted) return;
    try {
      await widget.session.api.post('supplier-payments/${p['id']}/void', {'reason': reason});
      await _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: dangerRed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _acc;
    if (a == null) return const SizedBox.shrink();
    final owed = asInt(a['owed']);
    final payments = ((a['payments'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (owed == 0 && payments.isEmpty && ((a['deliveries'] as List?) ?? const []).isEmpty) return const SizedBox.shrink();
    return Appear(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: owed > 0 ? warnSoft : Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(owed > 0 ? tr('Unadaiwa') : tr('Hudaiwi chochote'), style: TextStyle(fontSize: 12.5, color: owed > 0 ? warnAmber : mutedText, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(formatTsh(owed), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: owed > 0 ? warnAmber : inkColor)),
                Text(tr('Mizigo ya deni ambayo bado hujalipa.'), style: const TextStyle(fontSize: 12, color: mutedText)),
              ]),
            ),
            if (owed > 0)
              FilledButton.icon(
                onPressed: _pay,
                style: FilledButton.styleFrom(backgroundColor: warnAmber),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text(tr('Lipa')),
              ),
          ]),
          if (payments.isNotEmpty) ...[
            const Divider(height: 22),
            Text(tr('Malipo ya karibuni'), style: const TextStyle(fontSize: 12, color: mutedText, fontWeight: FontWeight.w700)),
            for (final p in payments.take(5))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(formatTsh(asInt(p['amount'])),
                    style: TextStyle(fontWeight: FontWeight.w700, decoration: p['voided'] == true ? TextDecoration.lineThrough : null, color: p['voided'] == true ? mutedText : inkColor)),
                subtitle: Text([p['paid_on'], methodLabel('${p['method']}'), if (p['voided'] == true) tr('imefutwa')].join(' · '), style: const TextStyle(fontSize: 12)),
                trailing: p['voided'] == true ? null : IconButton(tooltip: tr('Futa'), onPressed: () => _void(p), icon: const Icon(Icons.undo_rounded, size: 20)),
              ),
          ],
        ]),
      ),
    );
  }
}

class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.api, required this.supplierId, required this.name, required this.owed});

  final ApiClient api;
  final int supplierId;
  final String name;
  final int owed;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  late final _amount = TextEditingController(text: groupDigits(widget.owed));
  final _note = TextEditingController();
  String _method = 'cash';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = moneyValue(_amount.text) ?? 0;
    if (v <= 0) {
      setState(() => _error = tr('Weka kiasi.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post('suppliers/${widget.supplierId}/payments', {'amount': v, 'method': _method, if (_note.text.trim().isNotEmpty) 'note': _note.text.trim()});
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Lipa :name', {'name': widget.name}), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(tr('Unadaiwa :a kwa mizigo ya deni.', {'a': formatTsh(widget.owed)}), style: const TextStyle(color: mutedText)),
          const SizedBox(height: 14),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: const [MoneyInput()],
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            decoration: InputDecoration(prefixText: 'TSh ', labelText: tr('Kiasi'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
          ),
          const SizedBox(height: 12),
          SlidingSegments<String>(
            values: const ['cash', 'mobile', 'bank'],
            labels: [tr('Taslimu'), tr('Simu'), tr('Benki')],
            selected: _method,
            onChanged: (m) => setState(() => _method = m),
          ),
          const SizedBox(height: 12),
          TextField(controller: _note, maxLength: 255, decoration: InputDecoration(labelText: tr('Maelezo (si lazima)'), hintText: tr('mfano namba ya muamala'), counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: dangerRed))),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: Text(_busy ? tr('Inahifadhi…') : tr('Hifadhi malipo')),
          ),
        ]),
      );
}
