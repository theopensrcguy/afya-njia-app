import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api_client.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/location_picker.dart';
import '../../core/phone_field.dart';
import '../../core/session.dart';
import '../transfers/licence_picker.dart';
import 'saola_parts.dart';

/// v0.59.17 Saola → Duka jipya in the app: the web's form, standing in the shop.
/// Three cards (Duka, Mahali, Mmiliki). The owner's temporary PIN is shown once
/// after saving, as on the web, to tell in person if the SMS doesn't arrive.
/// Returns the new shop's id.
class SaolaNewShopScreen extends StatefulWidget {
  const SaolaNewShopScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaNewShopScreen> createState() => _SaolaNewShopScreenState();
}

class _SaolaNewShopScreenState extends State<SaolaNewShopScreen> {
  final _name = TextEditingController();
  final _licence = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  String? _licenceToken;
  ShopPlace _place = const ShopPlace();
  bool _saving = false;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void dispose() {
    for (final c in [_name, _licence, _owner, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _where() async {
    final p = await pickShopPlace(context, api: _api, initial: _place, title: tr('Mahali pa duka'));
    if (p != null && mounted) setState(() => _place = p);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _owner.text.trim().isEmpty || _phone.text.trim().isEmpty) {
      setState(() => _error = tr('Jaza jina la duka, jina la mmiliki na simu yake.'));
      return;
    }
    if (phoneProblem(_phone.text) != null) {
      setState(() => _error = phoneProblem(_phone.text));
      return;
    }
    setState(() => (_saving = true, _error = null));
    try {
      final r = await _api.post('saola/shops', {
        'name': _name.text.trim(),
        'owner_name': _owner.text.trim(),
        'owner_phone': _phone.text.trim(),
        if (_licence.text.trim().isNotEmpty) 'licence_number': _licence.text.trim(),
        'licence_token': _licenceToken,
        ..._place.toBody(),
      }) as Map<String, dynamic>;
      if (!mounted) return;
      await _done(r);
      if (mounted) Navigator.of(context).pop((r['id'] as num).toInt());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The temporary PIN, once (or "added to their other shop").
  Future<void> _done(Map<String, dynamic> r) {
    final pin = r['temporary_pin'] as String?;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: sGood, size: 44),
        title: Text(tr('":name" limesajiliwa', {'name': '${r['name']}'})),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (pin == null)
            Text('${r['message'] ?? ''}', textAlign: TextAlign.center)
          else ...[
            Text(tr('PIN ya muda ya :name', {'name': '${r['owner'] ?? ''}'}), textAlign: TextAlign.center, style: const TextStyle(color: sMuted)),
            const SizedBox(height: 8),
            GestureDetector(
              onLongPress: () => Clipboard.setData(ClipboardData(text: pin)),
              child: Text(pin, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 8, color: sDeep)),
            ),
            const SizedBox(height: 8),
            Text(
              r['sms'] == true
                  ? tr('Imetumwa kwa SMS pia. Inaonyeshwa mara hii moja tu: mwambie ana kwa ana kama SMS haijafika. Atachagua PIN yake mwenyewe akiingia.')
                  : tr('SMS haikutumwa. Mwambie PIN hii sasa: inaonyeshwa mara hii moja tu. Atachagua PIN yake mwenyewe akiingia.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: sMuted),
            ),
          ],
        ]),
        actions: [FilledButton(onPressed: () => Navigator.of(d).pop(), child: const T('Sawa'))],
      ),
    );
  }

  Widget _section(IconData icon, String title, List<Widget> children) => formSection(icon: icon, title: title, children: children);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Duka jipya'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _section(Icons.storefront_rounded, tr('Duka'), [
            formLabel(tr('Jina la duka')),
            TextField(controller: _name, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, decoration: formBox(tr('mfano Duka la Dawa Upendo'), onCard: true)),
            LicencePicker(api: _api, number: _licence, onToken: (t) => _licenceToken = t),
          ]),
          _section(Icons.place_rounded, tr('Mahali'), [
            const SizedBox(height: 10),
            ShopMapPreview(place: _place, onTap: _where),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(
                  _place.hasPoint || (_place.region ?? '').isNotEmpty ? _place.summary() : tr('Ukiwa dukani, gusa ramani kuweka mahali.'),
                  style: const TextStyle(fontSize: 12.5, color: sMuted),
                ),
              ),
              TextButton(onPressed: _where, child: T(_place.hasPoint ? 'Badilisha' : 'Weka')),
            ]),
          ]),
          _section(Icons.person_rounded, tr('Mmiliki'), [
            formLabel(tr('Jina')),
            TextField(controller: _owner, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, decoration: formBox(tr('mfano Neema Mushi'), onCard: true)),
            PhoneField(controller: _phone, label: tr('Simu ya mmiliki'), helper: tr('Namba hii ndiyo atakayoingia nayo. Kama ana duka jingine, duka hili litaongezwa kwake.')),
          ]),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: sBad))),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: sDeep, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : T('Sajili duka', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ],
      ),
    );
  }
}
