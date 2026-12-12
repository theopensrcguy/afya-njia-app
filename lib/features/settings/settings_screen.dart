import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/format.dart';
import '../../core/loader.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../core/net_image.dart';

/// Mipangilio (v0.52): the shop's own settings, the same as the web's
/// /mipangilio. One GET settings feeds every section; each change is a
/// PATCH settings (or the types / units / logo routes), and the server
/// decides who may change what. Sections someone can't change are hidden
/// or shown read-only, so nobody has to call to ask why a switch is grey.
///
/// [openScreen] lets the getting-started steps open screens outside
/// settings (receive, stock, staff, the till): home passes it in.
typedef OpenScreen = void Function(BuildContext context, String screen);

class SettingsStore extends ChangeNotifier {
  SettingsStore(this.session);

  final Session session;
  Map<String, dynamic>? data;
  String? error;

  ApiClient get api => session.api;
  Map<String, dynamic> get can => (data?['can'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic> part(String k) => (data?[k] as Map?)?.cast<String, dynamic>() ?? const {};
  List<Map<String, dynamic>> list(String k) => ((data?[k] as List?) ?? const []).cast<Map<String, dynamic>>();

  void changed() => notifyListeners();

  Future<void> load() async {
    try {
      data = (await api.get('settings') as Map).cast<String, dynamic>();
      error = null;
    } on ApiException catch (e) {
      error = e.message;
    }
    notifyListeners();
  }

  /// Save, take the server's answer as the new state, and refresh "me"
  /// (the till's insurers and the receipt come from there).
  Future<void> patch(Map<String, dynamic> body) async {
    data = (await api.patch('settings', body) as Map).cast<String, dynamic>();
    notifyListeners();
    session.refreshMe();
  }
}

/// Runs [f]; says [ok] on success, the server's message on failure.
Future<bool> _guard(BuildContext context, Future<void> Function() f, [String? ok]) async {
  final m = ScaffoldMessenger.of(context);
  try {
    await f();
    if (ok != null) m.showSnackBar(SnackBar(content: Text(ok)));
    return true;
  } on ApiException catch (e) {
    m.showSnackBar(SnackBar(content: Text(e.message), backgroundColor: dangerRed));
    return false;
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.session, this.open, this.openScreen});

  final Session session;

  /// A section to open straight away ('receipt', 'rules', 'me'…).
  final String? open;
  final OpenScreen? openScreen;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _store = SettingsStore(widget.session);

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted && widget.open != null && _store.data != null) _go(widget.open!);
    });
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  void _go(String key) {
    final screen = switch (key) {
      'start' => _ChecklistScreen(store: _store, openScreen: widget.openScreen, openSection: _go),
      'shop' => _ShopScreen(store: _store),
      'receipt' => _ReceiptScreen(store: _store),
      'rules' => _RulesScreen(store: _store),
      'types' => _ListEditorScreen(store: _store, kind: 'types'),
      'expenses' => _ListEditorScreen(store: _store, kind: 'expenses'),
      'units' => _UnitsScreen(store: _store),
      'payments' => _PaymentsScreen(store: _store),
      'insurers' => _InsurersScreen(store: _store),
      'ordering' => _OrderingScreen(store: _store),
      'maktaba' => _LibraryScreen(store: _store),
      'me' => _MeScreen(store: _store),
      'news' => WhatsNewScreen(session: widget.session),
      _ => null,
    };
    if (screen == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)).then((_) => _store.load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(title: const T('Mipangilio'), backgroundColor: pageBackground, surfaceTintColor: Colors.transparent),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final d = _store.data;
          if (d == null) {
            return _store.error == null
                ? const Center(child: AfyaLoader())
                : Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_store.error!, textAlign: TextAlign.center)));
          }
          final can = _store.can;
          final c = _store.part('checklist');
          final rows = <(String, IconData, String, String?)>[
            ('shop', Icons.storefront_rounded, tr('Duka'), [d['shop']['name'], d['shop']['location']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ')),
            if (can['manage'] == true) ('receipt', Icons.receipt_long_rounded, tr('Risiti'), (d['shop']['logo_url'] ?? '') == '' ? tr('Nembo, simu, maneno ya mwisho') : tr('Ina nembo')),
            if (d['rules'] != null) ('rules', Icons.shield_outlined, tr('Sheria za kuuza'), tr('Punguzo hadi :p% · kufuta ndani ya dakika :m', {'p': d['rules']['helper_max_discount_percent'], 'm': d['rules']['helper_void_window_minutes']})),
            if (d['product_types'] != null) ('types', Icons.grid_view_rounded, tr('Aina za bidhaa'), (d['unsorted'] ?? 0) > 0 ? tr('Bidhaa :n bila aina', {'n': d['unsorted']}) : tr('aina :n', {'n': _store.list('product_types').where((x) => x['is_active'] == true).length})),
            if (d['expense_types'] != null) ('expenses', Icons.account_balance_wallet_outlined, tr('Aina za matumizi'), tr('aina :n', {'n': _store.list('expense_types').where((x) => x['is_active'] == true).length})),
            if (d['units'] != null) ('units', Icons.science_outlined, tr('Vipimo'), tr('Kidonge, kichupa, pakiti…')),
            if (d['payments'] != null)
              ('payments', Icons.payments_outlined, tr('Njia za malipo'),
                  [for (final x in _store.part('payments')['list'] as List? ?? const []) if (x['active'] == true) '${x['name']}'].join(', ')),
            if (d['insurers'] != null) ('insurers', Icons.health_and_safety_outlined, tr('Bima'), tr('zinazopokelewa :n', {'n': widget.session.user?.insurers.length ?? 0})),
            if (d['ordering'] != null) ('ordering', Icons.shopping_cart_checkout_rounded, tr('Kuagiza'), tr('Mzigo wa siku :n', {'n': d['ordering']['cover_days']})),
            // v0.64 Maktaba ya afya: be seen by patients nearby, share prices (both off until the owner says).
            if (d['library'] != null)
              ('maktaba', Icons.menu_book_rounded, tr('Maktaba ya afya'),
                  d['library']['listed'] == true ? tr('Duka linaonekana kwa wagonjwa wa karibu') : tr('Duka halionekani bado')),
          ];
          return RefreshIndicator(
            onRefresh: _store.load,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
              if (c.isNotEmpty && c['complete'] != true) Appear(child: ChecklistCard(checklist: c, onTap: () => _go('start'))),
              _group(tr('Duka lako'), [for (final r in rows) _tile(r.$1, r.$2, r.$3, r.$4)]),
              _group(tr('Mimi'), [
                _tile('me', Icons.verified_user_outlined, tr('Ruhusa zangu'),
                    d['me']['is_owner'] == true ? tr('Mmiliki: ruhusa zote') : tr('Unachoruhusiwa, na umuombe nani')),
                _tile('news', Icons.auto_awesome_outlined, tr('Kipya'), tr('Kilichobadilika kwenye masasisho')),
              ]),
            ]),
          );
        },
      ),
    );
  }

  Widget _group(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 0, 6), child: Text(title.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mutedText, letterSpacing: .4))),
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: Column(children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 60),
                children[i],
              ],
            ]),
          ),
        ]),
      );

  Widget _tile(String key, IconData icon, String title, String? sub) => ListTile(
        onTap: () => _go(key),
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 19, color: primaryStrong),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, color: inkColor)),
        subtitle: sub == null || sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: mutedText)),
        trailing: const Icon(Icons.chevron_right_rounded, color: mutedText),
      );
}

// ---------------------------------------------------------------- shared bits

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.why, required this.children, this.bottom});

  final String title;
  final String why;
  final List<Widget> children;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: pageBackground,
        appBar: AppBar(title: Text(title), backgroundColor: pageBackground, surfaceTintColor: Colors.transparent),
        bottomNavigationBar: bottom == null ? null : SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: bottom)),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
          Text(why, style: const TextStyle(fontSize: 13, color: mutedText, height: 1.4)),
          ...children,
        ]),
      );
}

Widget _card(List<Widget> children) => Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

Widget _readOnly(String text) => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.lock_outline_rounded, size: 18, color: infoBlue),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: inkColor))),
      ]),
    );

Widget _saveButton(bool busy, VoidCallback? onPressed, [String? label]) => FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      onPressed: busy ? null : onPressed,
      child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(label ?? tr('Hifadhi')),
    );

// ---------------------------------------------------------------- Kuanza

/// The owner's getting-started card: on home and at the top of Mipangilio.
class ChecklistCard extends StatelessWidget {
  const ChecklistCard({super.key, required this.checklist, required this.onTap, this.onClose});

  final Map<String, dynamic> checklist;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final done = (checklist['done'] as num).toInt();
    final total = (checklist['total'] as num).toInt();
    final steps = (checklist['steps'] as List).cast<Map<String, dynamic>>();
    final next = steps.where((s) => s['done'] != true).firstOrNull;
    return Pressable(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: primarySoft, width: 1.5)),
        child: Row(children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(alignment: Alignment.center, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: done / (total == 0 ? 1 : total)),
                duration: Motion.of(context, const Duration(milliseconds: 700)),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => CircularProgressIndicator(value: v, strokeWidth: 5, backgroundColor: primarySoft, color: brandGreen, strokeCap: StrokeCap.round),
              ),
              Text('$done/$total', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: inkColor)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const T('Kuanza: weka duka tayari', style: TextStyle(fontWeight: FontWeight.w800, color: inkColor)),
              const SizedBox(height: 2),
              Text(next == null ? tr('Hatua zote zimekamilika.') : tr('Inayofuata: :s', {'s': next['title']}),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: mutedText)),
            ]),
          ),
          if (onClose != null)
            IconButton(onPressed: onClose, tooltip: tr('Ficha'), icon: const Icon(Icons.close_rounded, size: 20, color: mutedText))
          else
            const Icon(Icons.chevron_right_rounded, color: mutedText),
        ]),
      ),
    );
  }
}

class _ChecklistScreen extends StatelessWidget {
  const _ChecklistScreen({required this.store, required this.openScreen, required this.openSection});

  final SettingsStore store;
  final OpenScreen? openScreen;
  final void Function(String) openSection;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final c = store.part('checklist');
          final steps = ((c['steps'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final next = steps.where((s) => s['done'] != true).firstOrNull;
          return _Page(
            title: tr('Kuanza'),
            why: c['complete'] == true ? tr('Hatua zote zimekamilika. Duka liko tayari.') : tr('Hatua :d kati ya :t zimekamilika. Kila hatua inakupeleka mahali pake.', {'d': c['done'], 't': c['total']}),
            children: [
              _card([
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 56),
                  _step(context, i, steps[i], steps[i] == next),
                ],
              ]),
              const SizedBox(height: 12),
              SwitchListTile(
                value: c['dismissed'] != true,
                onChanged: (v) => _guard(context, () => store.patch({'checklist_dismissed': !v})),
                title: const T('Onyesha orodha hii mwanzoni', style: TextStyle(fontSize: 14)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ],
          );
        },
      );

  Widget _step(BuildContext context, int i, Map<String, dynamic> s, bool isNext) {
    final done = s['done'] == true;
    final screen = '${s['screen']}';
    void open() {
      if (screen.startsWith('settings/')) {
        openSection(screen.substring(9));
      } else {
        openScreen?.call(context, screen);
      }
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      color: isNext ? primarySoft.withValues(alpha: .55) : Colors.transparent,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? brandGreen : Colors.white,
            border: Border.all(color: done || isNext ? brandGreen : const Color(0xFFDCE6E1), width: 1.5),
          ),
          child: done ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryStrong)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s['title']}', style: TextStyle(fontWeight: done ? FontWeight.w500 : FontWeight.w700, color: done ? mutedText : inkColor, decoration: done ? TextDecoration.lineThrough : null)),
            const SizedBox(height: 2),
            Text('${s['why']}', style: const TextStyle(fontSize: 12.5, color: mutedText)),
            if (!done)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, runSpacing: 6, children: [
                  if (openScreen != null || screen.startsWith('settings/'))
                    (isNext ? FilledButton.tonal : OutlinedButton.new)(onPressed: open, child: Text(tr('Fungua'))),
                  if (s['manual'] == true)
                    FilledButton(
                      onPressed: () {
                        final reviewed = [
                          for (final x in ((store.part('checklist')['steps'] as List?) ?? const []).cast<Map<String, dynamic>>())
                            if (x['manual'] == true && x['done'] == true) '${x['key']}',
                          '${s['key']}',
                        ];
                        _guard(context, () => store.patch({'reviewed': reviewed}), tr('Asante. Imewekwa alama.'));
                      },
                      child: Text(tr('Nimekagua')),
                    ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Duka

class _ShopScreen extends StatefulWidget {
  const _ShopScreen({required this.store});

  final SettingsStore store;

  @override
  State<_ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<_ShopScreen> {
  late final _shop = widget.store.part('shop');
  late final _name = TextEditingController(text: '${_shop['name'] ?? ''}');
  late final _phone = TextEditingController(text: _local('${_shop['phone_raw'] ?? ''}'));
  late final _place = TextEditingController(text: '${_shop['location'] ?? ''}');
  bool _busy = false;

  static String _local(String raw) => raw.isEmpty ? '' : raw.startsWith('255') ? '0${raw.substring(3)}' : '+$raw';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _place.dispose();
    super.dispose();
  }

  // v0.52.1: read first; "Badilisha" opens the form; saving comes back here with a note.
  bool _editing = false;
  String? _savedAt;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final shop = widget.store.part('shop');
          final owner = widget.store.can['shop'] == true;
          final code = '${shop['shop_code'] ?? ''}';
          Widget row(String label, String value) => ListTile(
                dense: true,
                title: Text(label, style: const TextStyle(fontSize: 12.5, color: mutedText)),
                subtitle: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: inkColor)),
              );
          final view = _card([
            row(tr('Jina'), '${shop['name']}'),
            row(tr('Simu'), '${shop['phone'] ?? '—'}'),
            row(tr('Mahali'), '${shop['location'] ?? '—'}'),
            ListTile(
              dense: true,
              title: Text(tr('Namba ya duka'), style: const TextStyle(fontSize: 12.5, color: mutedText)),
              subtitle: Text(code, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: inkColor)),
              trailing: IconButton(
                tooltip: tr('Nakili'),
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Imenakiliwa.'))));
                },
              ),
            ),
          ]);
          if (!owner) {
            return _Page(title: tr('Duka'), why: tr('Taarifa za duka. Mmiliki ndiye anayezibadilisha.'), children: [view]);
          }
          if (!_editing) {
            return _Page(
              title: tr('Duka'),
              why: tr('Jina, namba ya simu na mahali vinaonekana juu ya risiti. Namba ya duka ni ya kuunganisha na duka jingine.'),
              bottom: _saveButton(false, () {
                _name.text = '${shop['name'] ?? ''}';
                _phone.text = _local('${shop['phone_raw'] ?? ''}');
                _place.text = '${shop['location'] ?? ''}';
                setState(() {
                  _editing = true;
                  _savedAt = null;
                });
              }, tr('Badilisha')),
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: _savedAt == null
                      ? const SizedBox.shrink()
                      : Container(
                          key: ValueKey(_savedAt),
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(12)),
                          child: Row(children: [
                            const Icon(Icons.check_circle_rounded, color: primaryStrong, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text(tr('Taarifa za duka zimehifadhiwa :t.', {'t': _savedAt}), style: const TextStyle(color: primaryStrong, fontWeight: FontWeight.w600))),
                          ]),
                        ),
                ),
                view,
              ],
            );
          }
          return _Page(
            title: tr('Badilisha duka'),
            why: tr('Badilisha kisha bonyeza Hifadhi. Risiti zitaonyesha taarifa mpya mara moja.'),
            bottom: Row(children: [
              Expanded(child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: _busy ? null : () => setState(() => _editing = false),
                child: Text(tr('Ghairi')),
              )),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: _saveButton(_busy, () async {
                setState(() => _busy = true);
                final ok = await _guard(context, () => widget.store.patch({'name': _name.text.trim(), 'phone': _phone.text.trim(), 'location': _place.text.trim()}), tr('Taarifa za duka zimehifadhiwa.'));
                if (!mounted) return;
                final now = TimeOfDay.now();
                setState(() {
                  _busy = false;
                  if (ok) {
                    _editing = false;
                    _savedAt = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                  }
                });
              })),
            ]),
            children: [
              formLabel(tr('Jina la duka')),
              TextField(controller: _name, maxLength: 80, decoration: formBox(null, counter: ''), textCapitalization: TextCapitalization.words),
              formLabel(tr('Simu ya duka')),
              TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: formBox('0712 345 678')),
              Padding(padding: const EdgeInsets.only(top: 4, left: 2), child: Text(tr('Wateja wanapiga namba hii, si yako binafsi.'), style: const TextStyle(fontSize: 12, color: mutedText))),
              formLabel(tr('Mahali')),
              TextField(controller: _place, maxLength: 120, decoration: formBox(tr('mfano Sinza, Dar es Salaam'), counter: '')),
            ],
          );
        },
      );
}

// ---------------------------------------------------------------- Risiti

class _ReceiptScreen extends StatefulWidget {
  const _ReceiptScreen({required this.store});

  final SettingsStore store;

  @override
  State<_ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<_ReceiptScreen> {
  late final _r = widget.store.part('receipt');
  late final _tin = TextEditingController(text: '${_r['tin'] ?? ''}');
  late final _footer = TextEditingController(text: '${_r['footer'] ?? ''}');
  bool _busy = false;
  bool _logoBusy = false;

  @override
  void dispose() {
    _tin.dispose();
    _footer.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    final m = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 88);
      if (file == null) return;
      setState(() => _logoBusy = true);
      final bytes = await file.readAsBytes();
      final name = file.name.contains('.') ? file.name : '${file.name}.png';
      await widget.store.api.upload('settings/logo', 'logo', bytes, name);
      await widget.store.load();
      widget.store.session.refreshMe();
      m.showSnackBar(SnackBar(content: Text(tr('Nembo imewekwa. Itaonekana kwenye risiti.'))));
    } on ApiException catch (e) {
      m.showSnackBar(SnackBar(content: Text(e.message), backgroundColor: dangerRed));
    } catch (_) {
      m.showSnackBar(SnackBar(content: Text(tr('Picha hazikufunguka. Ruhusu Afya Njia kuona picha kwenye Settings.'))));
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _dropLogo() async {
    final yes = await confirmDialog(context, title: tr('Ondoa nembo?'), message: tr('Risiti zitaonyesha jina la duka tu.'), confirm: tr('Ondoa'), danger: true);
    if (yes != true || !mounted) return;
    await _guard(context, () async {
      await widget.store.api.delete('settings/logo');
      await widget.store.load();
      widget.store.session.refreshMe();
    }, tr('Nembo imeondolewa.'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final s = widget.store.part('shop');
          final r = widget.store.part('receipt');
          final logo = '${s['logo_url'] ?? ''}';
          Widget sw(String key, String title, String? sub, bool value, {bool enabled = true}) => SwitchListTile(
                value: value,
                onChanged: enabled ? (v) => _guard(context, () => widget.store.patch({key: v})) : null,
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 12)),
              );
          return _Page(
            title: tr('Risiti'),
            why: tr('Kinachoonekana kwenye risiti unayochapisha au kutuma WhatsApp.'),
            bottom: _saveButton(_busy, () async {
              setState(() => _busy = true);
              await _guard(context, () => widget.store.patch({'receipt_tin': _tin.text.trim(), 'receipt_footer': _footer.text.trim()}), tr('Risiti imehifadhiwa.'));
              if (mounted) setState(() => _busy = false);
            }),
            children: [
              formLabel(tr('Muundo wa risiti')),
              Row(children: [
                for (final l in _layouts) ...[
                  if (l != _layouts.first) const SizedBox(width: 8),
                  Expanded(child: _layoutCard(l, r['layout'] == l.$1)),
                ],
              ]),
              formLabel(tr('Upana wa karatasi')),
              SlidingSegments<int>(
                values: const [80, 58],
                labels: const ['80 mm', '58 mm'],
                selected: asInt(r['paper'] ?? 80),
                onChanged: (mm) => _guard(context, () => widget.store.patch({'receipt_paper': mm})),
              ),
              Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(tr('Printa nyingi za risiti ni 80 mm. Ndogo za mkononi ni 58 mm.'), style: const TextStyle(fontSize: 12, color: mutedText))),
              _card([
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Container(
                      width: 84,
                      height: 60,
                      decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFDCE6E1))),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: _logoBusy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : logo.isEmpty
                              ? const Icon(Icons.image_outlined, color: mutedText)
                              : NetImage(logo, fit: BoxFit.contain, fallback: const Icon(Icons.broken_image_outlined, color: mutedText)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const T('Nembo ya duka', style: TextStyle(fontWeight: FontWeight.w700)),
                        Text(tr('Inachapishwa kijivu kwenye printa ya risiti.'), style: const TextStyle(fontSize: 12, color: mutedText)),
                        Wrap(spacing: 6, children: [
                          TextButton(onPressed: _logoBusy ? null : _pickLogo, child: Text(logo.isEmpty ? tr('Pakia nembo') : tr('Badilisha nembo'))),
                          if (logo.isNotEmpty) TextButton(onPressed: _dropLogo, style: TextButton.styleFrom(foregroundColor: dangerRed), child: Text(tr('Ondoa'))),
                        ]),
                      ]),
                    ),
                  ]),
                ),
              ]),
              _card([
                sw('receipt_show_logo', tr('Onyesha nembo'), null, r['show_logo'] == true, enabled: logo.isNotEmpty),
                sw('receipt_show_phone', tr('Onyesha simu ya duka'), '${s['phone'] ?? tr('Weka namba kwenye Duka kwanza.')}', r['show_phone'] == true),
                sw('receipt_show_seller', tr('Onyesha aliyeuza'), tr('"Umehudumiwa na …"'), r['show_seller'] == true),
                // v0.66 a health line a day + QR to Afya
                sw('receipt_tip', tr('Kidokezo cha afya na QR'), tr('Mstari mmoja wa afya kila siku, na QR ya kurasa za Afya (wateja wanarudi kwako)'), r['tip'] != false),
              ]),
              formLabel('TIN (${tr('si lazima')})'),
              TextField(controller: _tin, maxLength: 30, decoration: formBox('123-456-789', counter: ''), onChanged: (_) => setState(() {})),
              formLabel(tr('Maneno ya mwisho')),
              TextField(controller: _footer, maxLength: 160, decoration: formBox('${r['default_footer'] ?? ''}', counter: ''), onChanged: (_) => setState(() {})),
              formLabel(tr('Mfano wa risiti')),
              Center(child: _preview(s, r)),
            ],
          );
        },
      );

  /// The three designs (v0.52.1), the same as the web's and the print page.
  List<(String, String, String)> get _layouts => [
        ('classic', tr('Kawaida'), tr('Katikati')),
        ('modern', tr('Kisasa'), tr('Jumla kwenye fremu')),
        ('compact', tr('Fupi'), tr('Karatasi kidogo')),
      ];

  Widget _layoutCard((String, String, String) l, bool on) {
    Widget bar(double w, {bool dark = false, bool center = false}) => Align(
          alignment: center ? Alignment.center : Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: w,
            child: Container(height: 4, margin: const EdgeInsets.only(bottom: 3), decoration: BoxDecoration(color: dark ? const Color(0xFF8A9893) : const Color(0xFFCFD8D4), borderRadius: BorderRadius.circular(2))),
          ),
        );
    final thumb = switch (l.$1) {
      'modern' => [
          Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: const Color(0xFF8A9893), borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 4),
            Expanded(child: bar(.8, dark: true)),
          ]),
          bar(1), bar(1),
          Container(height: 9, decoration: BoxDecoration(border: Border.all(color: const Color(0xFF556666), width: 1.5), borderRadius: BorderRadius.circular(2))),
        ],
      'compact' => [bar(.45, dark: true, center: true), bar(1), bar(1), bar(1, dark: true)],
      _ => [bar(.5, dark: true, center: true), bar(.7, center: true), bar(1), bar(1), Align(alignment: Alignment.centerRight, child: SizedBox(width: 30, child: bar(1, dark: true)))],
    };
    return Pressable(
      onTap: on ? null : () => _guard(context, () => widget.store.patch({'receipt_layout': l.$1}), tr('Muundo wa risiti umebadilishwa.')),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: on ? primarySoft : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? brandGreen : const Color(0xFFDCE6E1), width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 48,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFDCE6E1))),
            child: Column(mainAxisSize: MainAxisSize.min, children: thumb),
          ),
          const SizedBox(height: 6),
          Text(l.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          Text(l.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: mutedText)),
        ]),
      ),
    );
  }

  Widget _preview(Map<String, dynamic> s, Map<String, dynamic> r) {
    final layout = '${r['layout'] ?? 'classic'}';
    final narrow = asInt(r['paper'] ?? 80) == 58;
    final modern = layout == 'modern';
    final mono = TextStyle(fontFamily: modern ? null : 'monospace', fontSize: narrow ? 10.5 : 11.5, color: const Color(0xFF111111), height: 1.4);
    final bold = mono.copyWith(fontWeight: FontWeight.w700);
    Widget line(String a, String b, {bool strong = false}) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(a, style: strong ? bold : mono)),
          Text(b, style: strong ? bold : mono),
        ]);
    const dash = Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, color: Color(0xFF999999)));
    final logo = r['show_logo'] == true ? '${s['logo_url'] ?? ''}' : '';
    final phone = r['show_phone'] == true ? '${s['phone'] ?? ''}' : '';
    final tin = _tin.text.trim();
    final footer = _footer.text.trim().isEmpty ? '${r['default_footer'] ?? ''}' : _footer.text.trim();
    final seller = r['show_seller'] == true ? (widget.store.session.user?.name ?? '') : '';
    Widget logoImg(double h) => ColorFiltered(
          colorFilter: const ColorFilter.matrix([.33, .33, .33, 0, 0, .33, .33, .33, 0, 0, .33, .33, .33, 0, 0, 0, 0, 0, 1, 0]),
          child: NetImage(logo, height: h, fit: BoxFit.contain, fallback: const SizedBox.shrink()),
        );
    const items = [('Panadol 500mg', 2, 'kadi', 1000, 2000), ('Amoxicillin 250mg', 1, 'kadi', 3500, 3500)];
    final body = switch (layout) {
      'modern' => <Widget>[
          Row(children: [
            if (logo.isNotEmpty) ...[logoImg(36), const SizedBox(width: 8)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['name']}', style: bold.copyWith(fontSize: 14)),
                Text([if ('${s['location'] ?? ''}'.isNotEmpty) '${s['location']}', if (phone.isNotEmpty) '${tr('Simu')}: $phone'].join(' · '), style: mono),
                if (tin.isNotEmpty) Text('TIN: $tin', style: mono),
              ]),
            ),
          ]),
          const Divider(height: 12, thickness: 2, color: Color(0xFF111111)),
          line('${tr('Risiti')} R-0042', '23/11 15:48'),
          const SizedBox(height: 4),
          for (final i in items) line('${i.$1}\n${groupDigits(i.$4)} / ${i.$3}', '${i.$2}   ${groupDigits(i.$5)}'),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(border: Border.all(color: const Color(0xFF111111), width: 2), borderRadius: BorderRadius.circular(6)),
            child: line(tr('Jumla'), 'TSh 5,500', strong: true),
          ),
          line(tr('Taslimu'), '5,500'),
          const Divider(height: 12, color: Color(0xFF999999)),
          if (seller.isNotEmpty) Text(tr('Umehudumiwa na :name', {'name': seller}), style: mono, textAlign: TextAlign.center),
          Text(footer, style: bold, textAlign: TextAlign.center),
        ],
      'compact' => <Widget>[
          if (logo.isNotEmpty) logoImg(26),
          Text([s['name'], if (phone.isNotEmpty) phone].join(' · '), style: bold, textAlign: TextAlign.center),
          Text('R-0042 · 23/11 15:48${tin.isNotEmpty ? ' · TIN $tin' : ''}', style: mono, textAlign: TextAlign.center),
          dash,
          for (final i in items) line('${i.$2}× ${i.$1}', groupDigits(i.$5)),
          dash,
          line('${tr('Jumla')} · ${tr('Taslimu')}', '5,500', strong: true),
          const SizedBox(height: 4),
          Text([if (seller.isNotEmpty) seller, footer].join(' · '), style: mono, textAlign: TextAlign.center),
        ],
      _ => <Widget>[
          if (logo.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: logoImg(48)),
          Text('${s['name']}', style: bold.copyWith(fontSize: 13), textAlign: TextAlign.center),
          if ('${s['location'] ?? ''}'.isNotEmpty) Text('${s['location']}', style: mono, textAlign: TextAlign.center),
          if (phone.isNotEmpty) Text('${tr('Simu')}: $phone', style: mono),
          if (tin.isNotEmpty) Text('TIN: $tin', style: mono),
          dash,
          for (final i in items) line('${i.$1} ×${i.$2}', groupDigits(i.$5)),
          dash,
          line(tr('Jumla'), 'TSh 5,500', strong: true),
          dash,
          if (seller.isNotEmpty) Text(tr('Umehudumiwa na :name', {'name': seller}), style: mono, textAlign: TextAlign.center),
          Text(footer, style: mono, textAlign: TextAlign.center),
        ],
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      width: narrow ? 200 : 270,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
    );
  }
}

// ---------------------------------------------------------------- Sheria za kuuza

class _RulesScreen extends StatefulWidget {
  const _RulesScreen({required this.store});

  final SettingsStore store;

  @override
  State<_RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<_RulesScreen> {
  late final _r = widget.store.part('rules');
  late final _disc = TextEditingController(text: '${_r['helper_max_discount_percent'] ?? 0}');
  late final _void = TextEditingController(text: '${_r['helper_void_window_minutes'] ?? 0}');
  late final _goal = TextEditingController(text: _r['daily_sales_target'] == null ? '' : groupDigits(asInt(_r['daily_sales_target'])));
  bool _busy = false;

  @override
  void dispose() {
    _disc.dispose();
    _void.dispose();
    _goal.dispose();
    super.dispose();
  }

  int? _n(String s) => int.tryParse(s.replaceAll(RegExp(r'\D'), ''));

  @override
  Widget build(BuildContext context) {
    final owner = widget.store.can['rules'] == true;
    final steps = ((widget.store.part('checklist')['steps'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final reviewed = steps.any((s) => s['key'] == 'rules' && s['done'] == true);
    if (!owner) {
      return _Page(title: tr('Sheria za kuuza'), why: tr('Zinawekwa na mmiliki.'), children: [
        _card([
          ListTile(title: const T('Punguzo la msaidizi, hadi'), trailing: Text('${_r['helper_max_discount_percent']}%')),
          ListTile(title: const T('Muda wa kufuta mauzo yake'), trailing: Text(tr('dakika :n', {'n': _r['helper_void_window_minutes']}))),
          ListTile(title: const T('Lengo la mauzo kwa siku'), trailing: Text(_r['daily_sales_target'] == null ? '—' : 'TSh ${groupDigits(asInt(_r['daily_sales_target']))}')),
        ]),
        _readOnly(tr('Mmiliki pekee ndiye anayebadilisha sheria hizi.')),
      ]);
    }
    return _Page(
      title: tr('Sheria za kuuza'),
      why: tr('Zinawahusu wasaidizi. Mwenye ruhusa ya "Punguzo kubwa" au "Kufuta mauzo yoyote" hazimzuii.'),
      bottom: _saveButton(_busy, () async {
        setState(() => _busy = true);
        final ok = await _guard(context, () => widget.store.patch({
              'helper_max_discount_percent': _n(_disc.text) ?? 0,
              'helper_void_window_minutes': _n(_void.text) ?? 0,
              'daily_sales_target': _n(_goal.text),
            }), tr('Sheria zimehifadhiwa.'));
        if (mounted) setState(() => _busy = false);
        if (ok && context.mounted) Navigator.of(context).pop();
      }),
      children: [
        formLabel(tr('Punguzo la msaidizi, hadi')),
        TextField(controller: _disc, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: formBox('10').copyWith(suffixText: '%')),
        _hint(tr('Zaidi ya hapo, kaunta inakataa.')),
        formLabel(tr('Muda wa kufuta mauzo yake')),
        TextField(controller: _void, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: formBox('10').copyWith(suffixText: tr('dakika'))),
        _hint(tr('Baada ya hapo, aombe mwenye ruhusa.')),
        formLabel(tr('Lengo la mauzo kwa siku')),
        TextField(controller: _goal, keyboardType: TextInputType.number, inputFormatters: [MoneyInput()], decoration: formBox(tr('hakuna')).copyWith(prefixText: 'TSh ')),
        _hint(tr('Linaonekana kwenye Muhtasari.')),
        const SizedBox(height: 14),
        if (reviewed)
          Row(children: [const Icon(Icons.check_circle_rounded, color: brandGreen, size: 18), const SizedBox(width: 6), Text(tr('Umezikagua'), style: const TextStyle(color: mutedText))])
        else
          OutlinedButton(
            onPressed: () => _guard(context, () => widget.store.patch({
                  'reviewed': [for (final s in steps) if (s['manual'] == true && s['done'] == true) '${s['key']}', 'rules'],
                }), tr('Asante. Imewekwa alama.')).then((_) => setState(() {})),
            child: Text(tr('Nimekagua, ziko sawa')),
          ),
      ],
    );
  }

  Widget _hint(String t) => Padding(padding: const EdgeInsets.only(top: 4, left: 2), child: Text(t, style: const TextStyle(fontSize: 12, color: mutedText)));
}

// ---------------------------------------------------------------- Aina za bidhaa / matumizi

class _ListEditorScreen extends StatefulWidget {
  const _ListEditorScreen({required this.store, required this.kind});

  final SettingsStore store;
  final String kind; // types | expenses

  @override
  State<_ListEditorScreen> createState() => _ListEditorScreenState();
}

class _ListEditorScreenState extends State<_ListEditorScreen> {
  final _add = TextEditingController();
  bool get _types => widget.kind == 'types';
  String get _key => _types ? 'product_types' : 'expense_types';
  String get _base => _types ? 'product-categories' : 'expense-categories';

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  String _count(Map<String, dynamic> r) => _types ? tr('bidhaa :n', {'n': r['products']}) : tr('mara :n', {'n': r['used']});

  Future<void> _reorder(List<Map<String, dynamic>> on, int from, int to) async {
    final moved = on.removeAt(from);
    on.insert(to, moved);
    final off = widget.store.list(_key).where((r) => r['is_active'] != true);
    widget.store.data![_key] = [...on, ...off];
    setState(() {});
    tick();
    await _guard(context, () async {
      final r = (await widget.store.api.post('$_base/order', {'ids': [for (final x in on) x['id']]}) as Map).cast<String, dynamic>();
      widget.store.data![_key] = r[_key];
    });
  }

  Future<void> _rename(Map<String, dynamic> r) async {
    final name = await askText(context, title: tr('Badilisha jina'), label: tr('Jina'), initial: '${r['name']}', confirm: tr('Hifadhi'), required: true);
    if (name == null || name.isEmpty || !mounted) return;
    await _guard(context, () async {
      await widget.store.api.patch('$_base/${r['id']}', {'name': name});
      await widget.store.load();
    }, tr('Jina limebadilishwa.'));
  }

  Future<void> _setActive(Map<String, dynamic> r, bool on) async {
    if (!on && _types && (r['products'] ?? 0) > 0) {
      final yes = await confirmDialog(context,
          title: tr('Ficha ":name"?', {'name': r['name']}),
          message: tr('Bidhaa :n zitakuwa bila aina. Unaweza kuzipanga tena kwenye Hisa.', {'n': r['products']}),
          confirm: tr('Ficha'));
      if (yes != true || !mounted) return;
    }
    await _guard(context, () async {
      await widget.store.api.patch('$_base/${r['id']}', {'is_active': on});
      await widget.store.load();
    }, on ? tr(':name imerudishwa.', {'name': r['name']}) : tr(':name imefichwa.', {'name': r['name']}));
  }

  Future<void> _create() async {
    final name = _add.text.trim();
    if (name.isEmpty) return;
    final ok = await _guard(context, () async {
      await widget.store.api.post(_base, {'name': name});
      await widget.store.load();
    }, tr('Aina imeongezwa.'));
    if (ok) _add.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final all = widget.store.list(_key);
          final on = all.where((r) => r['is_active'] == true).toList();
          final off = all.where((r) => r['is_active'] != true).toList();
          return Scaffold(
            backgroundColor: pageBackground,
            appBar: AppBar(title: Text(_types ? tr('Aina za bidhaa') : tr('Aina za matumizi')), backgroundColor: pageBackground, surfaceTintColor: Colors.transparent),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
                child: Row(children: [
                  Expanded(child: TextField(controller: _add, maxLength: 60, textCapitalization: TextCapitalization.sentences, onSubmitted: (_) => _create(),
                      decoration: formBox(_types ? tr('mfano Dawa za macho') : tr('mfano Usafi'), counter: ''))),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _create, style: FilledButton.styleFrom(minimumSize: const Size(0, 50)), child: Text(tr('Ongeza'))),
                ]),
              ),
            ),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Text(
                _types
                    ? tr('Kaunta, hisa na ripoti zinapanga kwa aina hizi, kwa mpangilio huu. Shikilia ⠿ kusogeza.')
                    : tr('Unachochagua unapoandika matumizi. Iliyofichwa haionekani, lakini matumizi yake ya zamani yanabaki.'),
                style: const TextStyle(fontSize: 13, color: mutedText, height: 1.4),
              ),
              _card([
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (a, b) => _reorder(on, a, b),
                  children: [
                    for (var i = 0; i < on.length; i++)
                      Material(
                        key: ValueKey(on[i]['id']),
                        color: Colors.white,
                        child: ListTile(
                          contentPadding: const EdgeInsets.only(left: 4, right: 4),
                          leading: ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.drag_indicator_rounded, color: mutedText))),
                          title: Text('${on[i]['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text([_count(on[i]), on[i]['is_starter'] == true ? tr('ya mwanzo') : tr('ya duka lako')].join(' · '), style: const TextStyle(fontSize: 12)),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) => v == 'rename' ? _rename(on[i]) : _setActive(on[i], false),
                            itemBuilder: (_) => [
                              // Built-in types have translated names: they can be hidden, not renamed.
                              if (on[i]['is_starter'] != true) PopupMenuItem(value: 'rename', child: Text(tr('Badilisha jina'))),
                              PopupMenuItem(value: 'hide', child: Text(tr('Ficha'))),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ]),
              if (off.isNotEmpty) ...[
                formLabel(tr('Zilizofichwa (:n)', {'n': off.length})),
                _card([
                  for (final r in off)
                    ListTile(
                      title: Text('${r['name']}', style: const TextStyle(color: mutedText)),
                      subtitle: Text(_count(r), style: const TextStyle(fontSize: 12)),
                      trailing: TextButton(onPressed: () => _setActive(r, true), child: Text(tr('Rudisha'))),
                    ),
                ]),
              ],
            ]),
          );
        },
      );
}

// ---------------------------------------------------------------- Vipimo

class _UnitsScreen extends StatefulWidget {
  const _UnitsScreen({required this.store});

  final SettingsStore store;

  @override
  State<_UnitsScreen> createState() => _UnitsScreenState();
}

class _UnitsScreenState extends State<_UnitsScreen> {
  final _add = TextEditingController();
  SettingsStore get store => widget.store;

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  /// The shop's own units (v0.52.1): add, rename, remove (soft), bring back.
  Future<void> _units(Future<dynamic> call, String ok) => _guard(context, () async {
        final r = (await call as Map).cast<String, dynamic>();
        store.data!['units'] = r['units'];
        store.changed();
      }, ok);

  Future<void> _create() async {
    final n = _add.text.trim();
    if (n.isEmpty) return;
    await _units(store.api.post('settings/units', {'name': n}), tr('Kipimo kimeongezwa. Kitaonekana unapochagua kipimo.'));
    _add.clear();
  }

  Future<void> _rename(Map<String, dynamic> x) async {
    final to = await askText(context, title: tr('Badilisha jina la kipimo'), message: tr('":name" itabadilika kwenye bidhaa zote za duka.', {'name': x['name']}),
        label: tr('Jina jipya'), initial: '${x['name']}', confirm: tr('Badilisha'), required: true);
    if (to == null || to.isEmpty || !mounted) return;
    await _units(store.api.post('settings/units/rename', {'from': x['name'], 'to': to}), tr('Jina limebadilishwa.'));
  }

  Future<void> _remove(Map<String, dynamic> x) async {
    if ((x['products'] ?? 0) > 0) {
      final yes = await confirmDialog(context,
          title: tr('Ondoa ":name"?', {'name': x['name']}),
          message: tr('Bidhaa :n zina kipimo hiki; zitaendelea kuuzwa nacho. Hakitaonekana tu unapochagua kipimo. Unaweza kukirudisha.', {'n': x['products']}),
          confirm: tr('Ondoa'));
      if (yes != true || !mounted) return;
    }
    await _units(store.api.delete('settings/units', {'name': x['name']}), tr(':name kimeondolewa.', {'name': x['name']}));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final u = store.part('units');
          final std = ((u['standard'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final mine = ((u['shop'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final removed = ((u['removed'] as List?) ?? const []).cast<Map<String, dynamic>>();
          return _Page(
            title: tr('Vipimo'),
            why: tr('Kilichozimwa hakionekani unapochagua kipimo; bidhaa zilizo nacho zinaendelea kuuzwa.'),
            children: [
              _card([
                for (final x in std)
                  SwitchListTile(
                    value: x['on'] == true,
                    title: Text('${x['label']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text((x['products'] ?? 0) > 0 ? tr('bidhaa :n', {'n': x['products']}) : tr('haitumiki'), style: const TextStyle(fontSize: 12)),
                    onChanged: (v) => _guard(context, () => store.patch({
                          'units_hidden': [for (final y in std) if (y['name'] == x['name'] ? !v : y['on'] != true) '${y['name']}'],
                        })),
                  ),
              ]),
              formLabel(tr('Vipimo vya duka lako')),
              Text(tr('Vipimo ambavyo duka lako limeongeza. Badilisha jina lililokosewa (linabadilika kwenye bidhaa zote), au ondoa usichotumia.'),
                  style: const TextStyle(fontSize: 12, color: mutedText)),
              if (mine.isNotEmpty)
                _card([
                  for (final x in mine)
                    ListTile(
                      title: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text([
                        (x['products'] ?? 0) > 0 ? tr('bidhaa :n', {'n': x['products']}) : tr('haitumiki bado'),
                        if (x['added_here'] == true) tr('umeongeza wewe'),
                      ].join(' · '), style: const TextStyle(fontSize: 12)),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) => v == 'rename' ? _rename(x) : _remove(x),
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'rename', child: Text(tr('Badilisha jina'))),
                          PopupMenuItem(value: 'remove', child: Text(tr('Ondoa'), style: const TextStyle(color: dangerRed))),
                        ],
                      ),
                    ),
                ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: _add, maxLength: 30, onSubmitted: (_) => _create(), decoration: formBox(tr('mfano Pakiti ya 30'), counter: ''))),
                const SizedBox(width: 8),
                FilledButton(onPressed: _create, style: FilledButton.styleFrom(minimumSize: const Size(0, 50)), child: Text(tr('Ongeza'))),
              ]),
              if (removed.isNotEmpty) ...[
                formLabel(tr('Zilizoondolewa (:n)', {'n': removed.length})),
                _card([
                  for (final x in removed)
                    ListTile(
                      title: Text('${x['name']}', style: const TextStyle(color: mutedText)),
                      trailing: TextButton(
                        onPressed: () => _units(store.api.post('settings/units/restore', {'name': x['name']}), tr(':name kimerudishwa.', {'name': x['name']})),
                        child: Text(tr('Rudisha')),
                      ),
                    ),
                ]),
              ],
            ],
          );
        },
      );
}

// ---------------------------------------------------------------- Bima

class _InsurersScreen extends StatefulWidget {
  const _InsurersScreen({required this.store});

  final SettingsStore store;

  @override
  State<_InsurersScreen> createState() => _InsurersScreenState();
}

class _InsurersScreenState extends State<_InsurersScreen> {
  final _add = TextEditingController();
  SettingsStore get store => widget.store;

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  /// The shop's own insurers (v0.52.1): the answer is the whole settings page.
  Future<bool> _call(Future<dynamic> call, String ok) => _guard(context, () async {
        store.data = (await call as Map).cast<String, dynamic>();
        store.changed();
        store.session.refreshMe(); // the till's list
      }, ok);

  Future<void> _create() async {
    final n = _add.text.trim();
    if (n.isEmpty) return;
    if (await _call(store.api.post('settings/insurers', {'name': n}), tr('Bima imeongezwa.'))) _add.clear();
  }

  Future<void> _rename(Map<String, dynamic> x) async {
    final to = await askText(context, title: tr('Badilisha jina la bima'), message: tr('Madai yaliyoandikwa kwa ":name" yatahamia jina jipya.', {'name': x['name']}),
        label: tr('Jina jipya'), initial: '${x['name']}', confirm: tr('Badilisha'), required: true);
    if (to == null || to.isEmpty || !mounted) return;
    await _call(store.api.patch('settings/insurers', {'from': x['name'], 'to': to}), tr('Jina limebadilishwa.'));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final b = store.part('insurers');
          final std = ((b['standard'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final mine = ((b['custom'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final removed = ((b['removed'] as List?) ?? const []).cast<Map<String, dynamic>>();
          String claims(Map<String, dynamic> x) => (x['claims'] ?? 0) > 0 ? tr('madai :n', {'n': x['claims']}) : tr('hakuna madai');
          return _Page(
            title: tr('Bima'),
            why: tr('Bima ambazo duka linapokea. Zinaonekana kaunta unapochagua malipo ya bima, kwenye simu na kwenye kompyuta.'),
            children: [
              _card([
                for (final x in std)
                  CheckboxListTile(
                    value: x['on'] == true,
                    title: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: (x['claims'] ?? 0) > 0 ? Text(tr('madai :n', {'n': x['claims']}), style: const TextStyle(fontSize: 12)) : null,
                    onChanged: (v) => _guard(context, () => store.patch({
                          'insurers_hidden': [for (final y in std) if (y['name'] == x['name'] ? v != true : y['on'] != true) '${y['name']}'],
                        })),
                  ),
              ]),
              formLabel(tr('Bima za duka lako')),
              Text(tr('Ulizoongeza mwenyewe. Ukibadilisha jina, madai yake yanafuata. Ukiondoa, madai ya zamani yanabaki na unaweza kuirudisha.'),
                  style: const TextStyle(fontSize: 12, color: mutedText)),
              if (mine.isNotEmpty)
                _card([
                  for (final x in mine)
                    ListTile(
                      title: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(claims(x), style: const TextStyle(fontSize: 12)),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) => v == 'rename'
                            ? _rename(x)
                            : _call(store.api.delete('settings/insurers', {'name': x['name']}), tr(':name imeondolewa. Unaweza kuirudisha chini ya "Zilizoondolewa".', {'name': x['name']})),
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'rename', child: Text(tr('Badilisha jina'))),
                          PopupMenuItem(value: 'remove', child: Text(tr('Ondoa'), style: const TextStyle(color: dangerRed))),
                        ],
                      ),
                    ),
                ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: _add, maxLength: 40, onSubmitted: (_) => _create(), decoration: formBox(tr('mfano Bima ya kampuni yetu'), counter: ''))),
                const SizedBox(width: 8),
                FilledButton(onPressed: _create, style: FilledButton.styleFrom(minimumSize: const Size(0, 50)), child: Text(tr('Ongeza'))),
              ]),
              if (removed.isNotEmpty) ...[
                formLabel(tr('Zilizoondolewa (:n)', {'n': removed.length})),
                _card([
                  for (final x in removed)
                    ListTile(
                      title: Text('${x['name']}', style: const TextStyle(color: mutedText)),
                      subtitle: Text(claims(x), style: const TextStyle(fontSize: 12)),
                      trailing: TextButton(
                        onPressed: () => _call(store.api.post('settings/insurers/restore', {'name': x['name']}), tr(':name itaonekana kaunta.', {'name': x['name']})),
                        child: Text(tr('Rudisha')),
                      ),
                    ),
                ]),
              ],
            ],
          );
        },
      );
}

// ---------------------------------------------------------------- Njia za malipo (v0.54)

/// The ways the checkout offers, in this order: the built-in ones (Taslimu
/// always; Simu, Bima, Deni can be switched off) and the shop's own Lipa
/// numbers and cards. Each of the shop's own is its own account in the Daftari.
class _PaymentsScreen extends StatefulWidget {
  const _PaymentsScreen({required this.store});

  final SettingsStore store;

  @override
  State<_PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<_PaymentsScreen> {
  SettingsStore get store => widget.store;

  Map<String, dynamic> get _p => store.part('payments');
  List<Map<String, dynamic>> get _list => ((_p['list'] as List?) ?? const []).cast<Map<String, dynamic>>();

  static String kindLabel(String k) => k == 'bank' ? tr('Benki / kadi') : tr('Simu');

  /// The shop's own ways answer with the whole list.
  Future<bool> _call(Future<dynamic> call, String ok) => _guard(context, () async {
        store.data!['payments'] = (await call as Map).cast<String, dynamic>();
        store.changed();
        store.session.refreshMe(); // the checkout's list
      }, ok);

  Future<void> _reorder(int from, int to) async {
    final list = [..._list];
    final moved = list.removeAt(from);
    list.insert(to, moved);
    store.data!['payments'] = {..._p, 'list': list};
    store.changed();
    tick();
    await _guard(context, () => store.patch({'payments_order': [for (final x in list) x['key']]}));
  }

  Future<void> _toggle(Map<String, dynamic> x, bool on) async {
    final msg = on ? tr(':name itaonekana kaunta.', {'name': x['name']}) : tr(':name haitaonekana kaunta.', {'name': x['name']});
    if (x['builtin'] == true) {
      await _guard(context, () => store.patch({
            'payments_off': [
              for (final y in _list)
                if (y['builtin'] == true && y['fixed'] != true && (y['key'] == x['key'] ? !on : y['active'] != true)) y['key'],
            ],
          }), msg);
    } else {
      await _call(store.api.patch('settings/payment-modes/${x['id']}', {'active': on}), msg);
    }
  }

  Future<void> _edit([Map<String, dynamic>? x]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _ModeSheet(mode: x),
    );
    if (body == null || !mounted) return;
    if (x == null) {
      await _call(store.api.post('settings/payment-modes', body), tr(':name imeongezwa. Itaonekana kaunta.', {'name': body['name']}));
    } else {
      await _call(store.api.patch('settings/payment-modes/${x['id']}', body), tr('Imehifadhiwa.'));
    }
  }

  Future<void> _remove(Map<String, dynamic> x) async {
    final uses = asInt(x['uses'] ?? 0);
    final ok = await confirmDialog(context,
        title: tr('Ondoa ":name"?', {'name': x['name']}),
        message: uses > 0
            ? tr('Mauzo :n ya zamani yanabaki na jina lake, na Daftari linaendelea kuionyesha. Unaweza kuirudisha.', {'n': uses})
            : tr('Haitaonekana kaunta. Unaweza kuirudisha.'),
        confirm: tr('Ondoa'),
        danger: true);
    if (ok != true || !mounted) return;
    await _call(store.api.delete('settings/payment-modes/${x['id']}'), tr(':name imeondolewa. Unaweza kuirudisha chini ya "Zilizoondolewa".', {'name': x['name']}));
  }

  String _sub(Map<String, dynamic> x) {
    if (x['builtin'] == true) {
      if (x['fixed'] == true) return tr('Chenji inatolewa kwa taslimu, kwa hiyo haizimwi.');
      return x['key'] == 'credit' ? tr('Kwa wenye ruhusa ya kuuza kwa deni.') : '';
    }
    final n = '${x['number'] ?? ''}';
    return [
      kindLabel('${x['kind']}'),
      if (n.isNotEmpty) tr('namba :n', {'n': n}),
      if (n.isNotEmpty && x['on_receipt'] == true) tr('kwenye risiti'),
      if (asInt(x['uses'] ?? 0) > 0) tr('mauzo :n', {'n': x['uses']}),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final list = _list;
          final removed = ((_p['removed'] as List?) ?? const []).cast<Map<String, dynamic>>();
          return _Page(
            title: tr('Njia za malipo'),
            why: tr('Njia ambazo kaunta inaonyesha, kwa mpangilio huu, kwenye simu na kwenye kompyuta. Ongeza Lipa namba zako (M-Pesa, Mixx, Airtel Money) au kadi ya benki: kila moja inapata akaunti yake kwenye Daftari.'),
            bottom: FilledButton.icon(
              onPressed: () => _edit(),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Ongeza njia ya malipo')),
            ),
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: _reorder,
                  children: [
                    for (var i = 0; i < list.length; i++)
                      Material(
                        key: ValueKey(list[i]['key']),
                        color: Colors.white,
                        child: ListTile(
                          contentPadding: const EdgeInsets.only(left: 4, right: 8),
                          leading: ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.drag_indicator_rounded, color: mutedText))),
                          title: Row(children: [
                            Flexible(child: Text('${list[i]['name']}', overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w600, color: list[i]['active'] == true ? inkColor : mutedText))),
                            if (list[i]['builtin'] != true) ...[
                              const SizedBox(width: 6),
                              Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1), decoration: BoxDecoration(color: primarySoft, borderRadius: BorderRadius.circular(99)),
                                  child: Text(tr('ya duka lako'), style: const TextStyle(fontSize: 10.5, color: primaryStrong))),
                            ],
                          ]),
                          subtitle: _sub(list[i]).isEmpty ? null : Text(_sub(list[i]), style: const TextStyle(fontSize: 12)),
                          onTap: list[i]['builtin'] == true ? null : () => _edit(list[i]),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (list[i]['builtin'] != true)
                              PopupMenuButton<String>(
                                onSelected: (v) => v == 'edit' ? _edit(list[i]) : _remove(list[i]),
                                itemBuilder: (_) => [
                                  PopupMenuItem(value: 'edit', child: Text(tr('Badilisha'))),
                                  PopupMenuItem(value: 'remove', child: Text(tr('Ondoa'), style: const TextStyle(color: dangerRed))),
                                ],
                              ),
                            if (list[i]['fixed'] == true)
                              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(tr('daima'), style: const TextStyle(fontSize: 12, color: mutedText)))
                            else
                              Switch.adaptive(value: list[i]['active'] == true, onChanged: (v) => _toggle(list[i], v)),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(tr('Aina inaamua inakaa wapi kwenye Daftari (Simu au Benki). Chenji na hesabu ya droo ni ya taslimu tu.'),
                  style: const TextStyle(fontSize: 12, color: mutedText)),
              if (removed.isNotEmpty) ...[
                formLabel(tr('Zilizoondolewa (:n)', {'n': removed.length})),
                _card([
                  for (final x in removed)
                    ListTile(
                      title: Text('${x['name']}', style: const TextStyle(color: mutedText)),
                      subtitle: asInt(x['uses'] ?? 0) > 0 ? Text(tr('mauzo :n', {'n': x['uses']}), style: const TextStyle(fontSize: 12)) : null,
                      trailing: TextButton(
                        onPressed: () => _call(store.api.post('settings/payment-modes/${x['id']}/restore', {}), tr(':name itaonekana kaunta.', {'name': x['name']})),
                        child: Text(tr('Rudisha')),
                      ),
                    ),
                ]),
              ],
            ],
          );
        },
      );
}

/// Add or change one of the shop's own ways. Pops the body to send.
class _ModeSheet extends StatefulWidget {
  const _ModeSheet({this.mode});

  final Map<String, dynamic>? mode;

  @override
  State<_ModeSheet> createState() => _ModeSheetState();
}

class _ModeSheetState extends State<_ModeSheet> {
  late final _name = TextEditingController(text: '${widget.mode?['name'] ?? ''}');
  late final _number = TextEditingController(text: '${widget.mode?['number'] ?? ''}');
  late String _kind = '${widget.mode?['kind'] ?? 'mobile'}';
  late bool _onReceipt = widget.mode?['on_receipt'] != false;
  String? _error;

  bool get _used => asInt(widget.mode?['uses'] ?? 0) > 0;

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  void _done() {
    final n = _name.text.trim();
    if (n.length < 2) {
      setState(() => _error = tr('Weka jina, mfano M-Pesa.'));
      return;
    }
    Navigator.of(context).pop(<String, dynamic>{
      'name': n,
      'number': _number.text.trim().isEmpty ? null : _number.text.trim(),
      if (!_used) 'kind': _kind,
      'on_receipt': _onReceipt,
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.mode == null ? tr('Njia mpya ya malipo') : tr('Badilisha :name', {'name': widget.mode!['name']}),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (_used) Text(tr('Mauzo :n ya zamani yatafuata jina jipya. Aina haibadiliki kwa sababu ina mauzo.', {'n': widget.mode!['uses']}),
              style: const TextStyle(fontSize: 12.5, color: mutedText)),
          const SizedBox(height: 14),
          TextField(controller: _name, maxLength: 40, autofocus: widget.mode == null, textCapitalization: TextCapitalization.words,
              decoration: formBox(tr('Jina, mfano M-Pesa'), counter: '')),
          const SizedBox(height: 10),
          TextField(controller: _number, maxLength: 40, keyboardType: TextInputType.text,
              decoration: formBox(tr('Lipa namba (si lazima)'), counter: '')),
          if (!_used) ...[
            const SizedBox(height: 10),
            SlidingSegments<String>(
              values: const ['mobile', 'bank'],
              labels: [tr('Simu'), tr('Benki / kadi')],
              selected: _kind,
              onChanged: (k) => setState(() => _kind = k),
            ),
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Aina inaamua inakaa wapi kwenye Daftari.'), style: const TextStyle(fontSize: 12, color: mutedText))),
          ],
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _onReceipt,
            onChanged: (v) => setState(() => _onReceipt = v),
            title: Text(tr('Onyesha namba kwenye risiti'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(tr('Mteja anaiona kwa malipo yajayo au deni.'), style: const TextStyle(fontSize: 12)),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(color: dangerRed)),
          const SizedBox(height: 8),
          _saveButton(false, _done, widget.mode == null ? tr('Ongeza') : tr('Hifadhi')),
        ]),
      );
}

// ---------------------------------------------------------------- Kuagiza

/// v0.64 Maktaba ya afya: the owner chooses whether the shop appears on the
/// public medicine pages, and whether its prices count in the usual ranges.
class _LibraryScreen extends StatelessWidget {
  const _LibraryScreen({required this.store});

  final SettingsStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final l = store.part('library');
          final located = l['has_location'] == true;
          return _Page(
            title: tr('Maktaba ya afya'),
            why: tr('Afya Njia ina kurasa za umma za dawa na maradhi. Wagonjwa wanaotafuta dawa karibu nao wanaweza kuona duka lako. Vyote viwili vimezimwa hadi uviwashe.'),
            children: [
              _card([
                SwitchListTile(
                  value: l['listed'] == true,
                  onChanged: located ? (v) => _guard(context, () => store.patch({'library_listed': v}), tr('Imehifadhiwa.')) : null,
                  title: Text(tr('Onekana kwa wagonjwa wa karibu'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(
                      located
                          ? tr('Jina, mahali na simu ya duka. Kwa dawa zisizohitaji cheti: "ipo" ukiwa nayo. Dawa za cheti: hatuonyeshi hisa wala bei.')
                          : tr('Mahali pa duka bado hapajawekwa. Wasiliana na Saola waweke, kisha uwashe hapa.'),
                      style: const TextStyle(fontSize: 12)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  value: l['prices'] == true,
                  onChanged: (v) => _guard(context, () => store.patch({'library_prices': v}), tr('Imehifadhiwa.')),
                  title: Text(tr('Shiriki bei kwenye bei za kawaida'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(tr('Bei zako zinachanganywa na za maduka 10 au zaidi; duka lako halitajwi kamwe. Dawa za cheti haziingii.'),
                      style: const TextStyle(fontSize: 12)),
                ),
              ]),
              if ('${l['url'] ?? ''}'.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('${l['url']}'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: Text(tr('Ona maktaba')),
                  ),
                ),
            ],
          );
        },
      );
}

class _OrderingScreen extends StatelessWidget {
  const _OrderingScreen({required this.store});

  final SettingsStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final o = store.part('ordering');
          final choices = ((o['cover_choices'] as List?) ?? const [7, 14, 30]).map((e) => (e as num).toInt()).toList();
          final dismiss = asInt(o['dismiss_days'] ?? 7);
          return _Page(
            title: tr('Kuagiza'),
            why: tr('Agiza inapendekeza kiasi kinachotosha siku hizi, na "si sasa" (×) inaficha bidhaa kwa muda huu.'),
            children: [
              formLabel(tr('Agiza mzigo wa kutosha')),
              SlidingSegments<int>(
                values: choices,
                labels: [for (final d in choices) tr('siku :n', {'n': d})],
                selected: asInt(o['cover_days'] ?? 14),
                onChanged: (d) => _guard(context, () => store.patch({'reorder_cover_days': d}), tr('Agiza itafunguka na siku :n.', {'n': d})),
              ),
              Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(tr('Unaweza kubadilisha kwenye Agiza kila mara; hii ndiyo inayofunguka kwanza.'), style: const TextStyle(fontSize: 12, color: mutedText))),
              formLabel(tr('"Si sasa" inaficha bidhaa kwa')),
              _card([
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(children: [
                    IconButton.filledTonal(onPressed: dismiss <= 1 ? null : () => _guard(context, () => store.patch({'reorder_dismiss_days': dismiss - 1})), icon: const Icon(Icons.remove_rounded)),
                    Expanded(child: Text(tr('siku :n', {'n': dismiss}), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                    IconButton.filledTonal(onPressed: dismiss >= 60 ? null : () => _guard(context, () => store.patch({'reorder_dismiss_days': dismiss + 1})), icon: const Icon(Icons.add_rounded)),
                  ]),
                ),
              ]),
              Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(tr('Inarudi mapema ikiisha kabisa au mzigo ukiingia.'), style: const TextStyle(fontSize: 12, color: mutedText))),
            ],
          );
        },
      );
}

// ---------------------------------------------------------------- Ruhusa zangu

class _MeScreen extends StatelessWidget {
  const _MeScreen({required this.store});

  final SettingsStore store;

  @override
  Widget build(BuildContext context) {
    final m = store.part('me');
    if (m['is_owner'] == true) {
      return _Page(title: tr('Ruhusa zangu'), why: tr('Wewe ni mmiliki: una ruhusa zote, na wewe ndiye unayewapa wafanyakazi ruhusa.'), children: const []);
    }
    final perms = ((m['permissions'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final ask = (m['ask'] as Map?)?.cast<String, dynamic>();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final p in perms) {
      groups.putIfAbsent('${p['group']}', () => []).add(p);
    }
    final has = perms.where((p) => p['has'] == true).length;
    Future<void> request(Map<String, dynamic> p) async {
      final text = tr('Habari, naomba ruhusa ya ":p" kwenye Afya Njia. Asante. (:name)', {'p': p['label'], 'name': m['name']});
      await launchUrl(Uri.parse('https://wa.me/${ask?['phone_raw'] ?? ''}?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
    }

    return _Page(
      title: tr('Ruhusa zangu'),
      why: tr('Unaruhusiwa :n kati ya :t. Unahitaji zaidi? Muombe mmiliki.', {'n': has, 't': perms.length}),
      children: [
        if (ask != null)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              const Icon(Icons.person_outline_rounded, color: infoBlue),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${ask['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text([tr('Mmiliki wa duka'), if (ask['phone'] != null) '${ask['phone']}'].join(' · '), style: const TextStyle(fontSize: 12, color: mutedText)),
                ]),
              ),
              if (ask['phone_raw'] != null)
                IconButton(tooltip: tr('Piga'), onPressed: () => launchUrl(Uri.parse('tel:+${ask['phone_raw']}')), icon: const Icon(Icons.call_outlined, color: infoBlue)),
            ]),
          ),
        for (final g in groups.entries) ...[
          formLabel(g.key.toUpperCase()),
          _card([
            for (final p in g.value)
              ListTile(
                leading: Icon(p['has'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: p['has'] == true ? brandGreen : const Color(0xFFC9D6D1)),
                title: Text('${p['label']}', style: TextStyle(fontWeight: p['has'] == true ? FontWeight.w700 : FontWeight.w500, color: p['has'] == true ? inkColor : mutedText)),
                subtitle: Text('${p['what']}', style: const TextStyle(fontSize: 12)),
                trailing: p['has'] != true && ask?['phone_raw'] != null ? TextButton(onPressed: () => request(p), child: Text(tr('Omba'))) : null,
              ),
          ]),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- Kipya

class WhatsNewScreen extends StatefulWidget {
  const WhatsNewScreen({super.key, required this.session});

  final Session session;

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  List<Map<String, dynamic>>? _all;

  @override
  void initState() {
    super.initState();
    widget.session.api.get('whatsnew').then((r) {
      if (mounted) setState(() => _all = (((r as Map)['all'] as List?) ?? const []).cast<Map<String, dynamic>>());
      widget.session.api.post('whatsnew/seen').catchError((_) => null);
    }).catchError((_) {
      if (mounted) setState(() => _all = const []);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: pageBackground,
        appBar: AppBar(title: const T('Kipya'), backgroundColor: pageBackground, surfaceTintColor: Colors.transparent),
        body: _all == null
            ? const Center(child: AfyaLoader())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
                for (var i = 0; i < _all!.length; i++)
                  Appear(
                    index: i,
                    child: _card([
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Row(children: [
                          Expanded(child: Text('${_all![i]['title']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                          Text('${_all![i]['key']}', style: const TextStyle(fontSize: 12, color: mutedText)),
                        ]),
                      ),
                      for (final it in ((_all![i]['items'] as List?) ?? const []).cast<Map<String, dynamic>>())
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Icons.circle, size: 6, color: brandGreen)),
                            const SizedBox(width: 10),
                            Expanded(child: Text('${it['text']}', style: const TextStyle(fontSize: 13.5, height: 1.4))),
                          ]),
                        ),
                      const SizedBox(height: 10),
                    ]),
                  ),
              ]),
      );
}
