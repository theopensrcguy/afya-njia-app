import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/loader.dart';
import '../../core/location_picker.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../billing/pay_dialog.dart';
import 'chain_screen.dart';
import 'licence_picker.dart';

/// "Maduka yangu": every shop this person is in, with one number and one PIN
/// (owner in one, worker in another…). Tap one to open it on this phone
/// without signing out. Owners can bring a shop of theirs that was registered
/// under another number onto this one (its code and its owner's PIN).
class MyShopsScreen extends StatefulWidget {
  const MyShopsScreen({super.key, required this.session, this.embedded = false, this.hideOwned = false});

  final Session session;

  /// v0.62 inside Biashara yangu → Matawi (no page of its own; the tree shows the owner's branches).
  final bool embedded;
  final bool hideOwned;

  @override
  State<MyShopsScreen> createState() => _MyShopsScreenState();
}

class _MyShopsScreenState extends State<MyShopsScreen> {
  List<Map<String, dynamic>>? _shops;
  List<Map<String, dynamic>> _requests = [];
  String? _error;
  bool _busy = false;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _api.get('my-shops') as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _shops = (r['shops'] as List).cast<Map<String, dynamic>>();
          _requests = ((r['requests'] as List?) ?? const []).cast<Map<String, dynamic>>();
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _switch(Map<String, dynamic> s) async {
    setState(() => _busy = true);
    try {
      final nav = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      await widget.session.switchShop((s['user_id'] as num).toInt());
      // The whole app now belongs to that shop: back to its home screen.
      nav.popUntil((r) => r.isFirst);
      messenger.showSnackBar(SnackBar(content: Text(tr('Sasa uko :shop.', {'shop': s['name']}))));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askNew() async {
    final sent = await FormSheet.open<bool>(context, _NewShopDialog(api: _api));
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Ombi limetumwa kwa Saola.'))));
      _load();
    }
  }

  Future<void> _pay(Map<String, dynamic> s) async {
    final paid = await payForShop(context, api: _api, placeId: (s['user_id'] as num).toInt(), shopName: '${s['name']}');
    if (paid) {
      _load();
      widget.session.refreshMe();
    }
  }

  Future<void> _cancel(Map<String, dynamic> r) async {
    try {
      await _api.delete('shop-requests/${r['id']}');
      _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  static const _billingLabels = {'free': 'Bure', 'trial': 'Majaribio ya bure', 'paid': 'Imelipwa', 'grace': 'Muda umepita', 'expired': 'Kusoma tu'};

  String _day(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  /// "Majaribio ya bure · mpaka 17/02/2027" (owners only; workers get null from the server).
  String? _billingLine(Map<String, dynamic> s) {
    final b = (s['subscription'] as Map?)?.cast<String, dynamic>();
    if (b == null) return null;
    final label = tr(_billingLabels[b['status']] ?? '${b['status']}');
    if (b['ends_on'] == null) return label;
    final ended = b['status'] == 'grace' || b['status'] == 'expired';
    return '$label · ${ended ? tr('iliisha :d', {'d': _day(b['ends_on'])}) : tr('mpaka :d', {'d': _day(b['ends_on'])})}';
  }

  Future<void> _add() async {
    final added = await showDialog<bool>(context: context, builder: (_) => _AddShopDialog(api: _api));
    if (added == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Duka limeongezwa kwenye maduka yako.'))));
      _load();
    }
  }

  Future<void> _where() async {
    try {
      final now = await _api.get('shop/location') as Map<String, dynamic>;
      if (!mounted) return;
      final p = await pickShopPlace(context, api: _api, initial: ShopPlace.fromJson(now));
      if (p == null) return;
      await _api.put('shop/location', p.toBody());
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Mahali pa duka pamehifadhiwa.'))));
      _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loading = Center(child: _error != null ? Text(_error!, style: const TextStyle(color: dangerRed)) : const AfyaLoader());
    final bar = AppBar(backgroundColor: pageBackground, title: const T('Maduka yangu', style: TextStyle(fontWeight: FontWeight.w800)));
    if (_shops == null) return widget.embedded ? Padding(padding: const EdgeInsets.all(24), child: loading) : Scaffold(appBar: bar, body: loading);
    final shown = widget.hideOwned ? _shops!.where((s) => s['role'] != 'owner').toList() : _shops!;
    final children = <Widget>[
              if (!widget.embedded) ...[
                const T('Maduka yote yaliyosajiliwa kwa namba yako. Unaingia mara moja kwa PIN yako, kisha unabadili duka bila kutoka.', style: TextStyle(color: mutedText)),
                const SizedBox(height: 12),
              ],
              if (widget.embedded && shown.isNotEmpty)
                const Padding(padding: EdgeInsets.only(bottom: 8), child: T('Maduka ninayofanyia kazi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              // v0.60 Maduka yote: an owner of 2+ shops sees them side by side (v0.62: Biashara yangu shows it when embedded).
              if (widget.session.user!.hasChain && !widget.embedded)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: const Color(0xFF0E3B31), borderRadius: BorderRadius.circular(18)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: const Icon(Icons.hub_outlined, color: Color(0xFF8FE6BE)),
                    title: const T('Maduka yote', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
                    subtitle: const T('Mauzo, faida na kinachokosekana: matawi yote kwa pamoja', style: TextStyle(color: Color(0xFFB7D3C9))),
                    trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChainScreen(session: widget.session))),
                  ),
                ),
              for (final s in shown)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: softCard(radius: 18),
                  child: ListTile(
                    leading: Icon(Icons.storefront_rounded, color: s['current'] == true ? brandGreen : mutedText),
                    title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text([
                      [
                        if (s['location'] != null) '${s['location']}',
                        if (s['role'] == 'helper') tr('mfanyakazi') else '${s['shop_code']}',
                      ].join(' · '),
                      ?_billingLine(s),
                    ].join('\n')),
                    isThreeLine: _billingLine(s) != null,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (s['can_pay_online'] == true && payInAppAllowed)
                        TextButton(onPressed: () => _pay(s), child: const T('Lipia')),
                      s['current'] == true
                          ? T('uko hapa', style: const TextStyle(color: brandGreen, fontWeight: FontWeight.w800))
                          : FilledButton(onPressed: _busy ? null : () => _switch(s), child: const T('Fungua')),
                    ]),
                  ),
                ),
              if (_error != null) Text(_error!, style: const TextStyle(color: dangerRed)),
              // v0.59.17 the owner puts the shop on the map from the phone, standing in it (was web-only)
              if (widget.session.user!.isOwner)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: softCard(radius: 18),
                  child: ListTile(
                    leading: const Icon(Icons.place_outlined, color: brandGreen),
                    title: const T('Mahali pa duka hili', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: const T('Ukiwa dukani: kwa ramani ya Saola na wateja wanaokutafuta'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _busy ? null : _where,
                  ),
                ),
              if (widget.session.user!.isOwner) ...[
                if (payInAppAllowed)
                T(
                    (_shops ?? const []).any((s) => s['can_pay_online'] == true)
                        ? 'Kila duka linalipiwa peke yake. Bonyeza "Lipia": simu yako itakuomba PIN ya pesa za simu, na tarehe inasogea yenyewe malipo yakithibitishwa.'
                        : 'Kila duka linalipiwa peke yake. Kulipia, wasiliana na Saola (Msaada); malipo yakipokelewa, tarehe inasogea yenyewe.',
                    style: const TextStyle(color: mutedText, fontSize: 12)),
                const SizedBox(height: 14),
                FilledButton.icon(onPressed: _askNew, icon: const Icon(Icons.add_business_outlined), label: const T('Omba duka jipya')),
                const SizedBox(height: 8),
                if (_requests.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const T('Maombi yako ya duka jipya', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final r in _requests)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        tr(const {'pending': 'Linasubiri Saola', 'approved': 'Limefunguliwa', 'rejected': 'Limekataliwa', 'cancelled': 'Umeghairi'}[r['status']] ?? '${r['status']}'),
                        if (r['decision_note'] != null) '${r['decision_note']}',
                      ].join(' · ')),
                      trailing: r['status'] == 'pending' ? TextButton(onPressed: () => _cancel(r), child: const T('Ghairi')) : null,
                    ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.link_rounded), label: const T('Ongeza duka langu jingine')),
                const SizedBox(height: 6),
                const T('Duka jipya linalosajiliwa na Saola kwa namba yako linaongezwa hapa lenyewe. Hiki ni kwa duka lako lililosajiliwa kwa namba nyingine.',
                    style: TextStyle(color: mutedText, fontSize: 12)),
              ],
            ];
    if (widget.embedded) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    return Scaffold(appBar: bar, body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: children));
  }
}

class _AddShopDialog extends StatefulWidget {
  const _AddShopDialog({required this.api});

  final ApiClient api;

  @override
  State<_AddShopDialog> createState() => _AddShopDialogState();
}

class _AddShopDialogState extends State<_AddShopDialog> {
  final _code = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post('my-shops', {'shop_code': _code.text.trim(), 'pin': _pin.text.trim()});
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // v0.66.9 fields with room between them, no 0/4 counter, Add only when both are filled
    final ready = _code.text.trim().length >= 3 && _pin.text.length == 4 && !_busy;
    return AlertDialog(
      title: const T('Ongeza duka langu jingine'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const T('Kwa duka lako lililosajiliwa kwa namba nyingine. Litahamia namba yako na PIN yako, kisha maduka yako yataweza kuhamishiana hisa.',
              style: TextStyle(fontSize: 13.5, color: mutedText, height: 1.4)),
          const SizedBox(height: 18),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('Namba ya duka hilo'), prefixIcon: const Icon(Icons.storefront_outlined), helperText: tr('Inaonekana kwenye Mipangilio ya duka hilo.')),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => ready ? _save() : null,
            decoration: InputDecoration(labelText: tr('PIN ya mmiliki wa duka hilo'), prefixIcon: const Icon(Icons.lock_outline_rounded), counterText: '', helperText: tr('Ndiyo uthibitisho kwamba duka ni lako.')),
          ),
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            child: _error == null ? const SizedBox(width: double.infinity) : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.error_outline_rounded, size: 18, color: dangerRed),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!, style: const TextStyle(color: dangerRed, fontSize: 13))),
              ]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const T('Ghairi')),
        FilledButton(
          onPressed: ready ? _save : null,
          child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const T('Ongeza'),
        ),
      ],
    );
  }
}

/// "Omba duka jipya": Saola checks the licence, then opens it on this number.
class _NewShopDialog extends StatefulWidget {
  const _NewShopDialog({required this.api});

  final ApiClient api;

  @override
  State<_NewShopDialog> createState() => _NewShopDialogState();
}

class _NewShopDialogState extends State<_NewShopDialog> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  final _licence = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _licenceToken; // v0.58 the attached licence, kept by the server for 2 hours

  @override
  void dispose() {
    for (final c in [_name, _location, _licence, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post('shop-requests', {
        'name': _name.text.trim(),
        'location': _location.text.trim().isEmpty ? null : _location.text.trim(),
        'licence_number': _licence.text.trim().isEmpty ? null : _licence.text.trim(),
        'licence_token': _licenceToken,
        'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // v0.59.15: a full-width sheet in the shared form look; the dialog's floating
    // labels overlapped the boxes on a phone.
    return FormSheet(
      title: tr('Omba duka jipya'),
      note: tr('Saola watahakiki leseni, kisha watalifungua kwenye namba yako na PIN yako, na majaribio ya bure. Utapata SMS.'),
      action: tr('Tuma ombi'),
      onAction: _send,
      busy: _busy,
      error: _error,
      children: [
        formLabel(tr('Jina la duka')),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, decoration: formBox(tr('mfano Duka la Dawa Upendo'))),
        formLabel(tr('Mahali')),
        TextField(controller: _location, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, decoration: formBox(tr('mfano Sinza, Dar es Salaam'))),
        LicencePicker(api: widget.api, number: _licence, onToken: (t) => _licenceToken = t),
        formLabel(tr('Ujumbe kwa Saola (si lazima)')),
        TextField(controller: _note, maxLines: 2, decoration: formBox(null)),
      ],
    );
  }
}
