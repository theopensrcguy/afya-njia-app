import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import 'saola_parts.dart';

/// v0.59.17 Saola → Orodha ya dawa and Majina ya maduka in the app: the web's
/// catalogue pages. Official lists (NEMLIT, TMDA, supplies) are read-only; Saola's
/// own entries can be added and edited. Shop names: add to the catalogue, link to
/// an entry (never renames the shop's product), or dismiss.

class SaolaCatalogueScreen extends StatefulWidget {
  const SaolaCatalogueScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaCatalogueScreen> createState() => _SaolaCatalogueScreenState();
}

class _SaolaCatalogueScreenState extends State<SaolaCatalogueScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  String? _source;
  final List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _meta;
  int _page = 1;
  bool _more = false;
  bool _loading = false;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() => _loading = true);
    final page = reset ? 1 : _page + 1;
    try {
      final d = await _api.get('saola/catalogue', query: {
        if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
        if (_source != null) 'source': _source!,
        'page': '$page',
      }) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
        _meta = d;
        _page = page;
        _more = d['has_more'] == true;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    final saved = await FormSheet.open<bool>(context, CatalogueEntryForm(api: _api, item: item));
    if (saved == true) _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final sources = ((_meta?['sources'] as Map?) ?? const {}).cast<String, dynamic>();
    final counts = ((_meta?['counts'] as Map?) ?? const {}).cast<String, dynamic>();
    final waiting = (_meta?['waiting'] as num?)?.toInt() ?? 0;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Orodha ya dawa'))),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: sDeep,
        foregroundColor: Colors.white,
        onPressed: () => _edit(),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Ongeza')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _q,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 350), () => _load(reset: true));
            },
            decoration: InputDecoration(
              hintText: tr('Tafuta jina au kiambato'),
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (final e in [MapEntry<String?, String>(null, tr('Zote')), ...sources.entries.map((x) => MapEntry<String?, String>(x.key, '${x.value}'))])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(e.key == null ? e.value : '${e.value} ${counts[e.key] ?? 0}'),
                  selected: _source == e.key,
                  onSelected: (_) {
                    setState(() => _source = e.key);
                    _load(reset: true);
                  },
                ),
              ),
          ]),
        ),
        if (waiting > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Material(
              color: const Color(0xFFFFF4DC),
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.rule_rounded, color: sWarn),
                title: Text(tr('Majina ya maduka :n yanasubiri mapitio', {'n': waiting}), style: const TextStyle(color: sWarn, fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right_rounded, color: sWarn),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaolaShopNamesScreen(session: widget.session))).then((_) => _load(reset: true)),
              ),
            ),
          ),
        Expanded(
          child: _error != null && _items.isEmpty
              ? Center(child: Text(_error!))
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (_more && n.metrics.pixels > n.metrics.maxScrollExtent - 300) _load();
                    return false;
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                    itemCount: _items.length + (_loading ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i >= _items.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                      final it = _items[i];
                      final sub = [it['ingredient'], it['strength'], it['form']].where((x) => (x ?? '').toString().isNotEmpty).join(' · ');
                      final linked = (it['shops_products'] as num?)?.toInt() ?? 0;
                      return Card(
                        elevation: 0,
                        color: Colors.white,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        child: ListTile(
                          title: Text('${it['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text([if (sub.isNotEmpty) sub, if (linked > 0) tr('bidhaa :n za maduka', {'n': linked})].join('\n'),
                              style: const TextStyle(fontSize: 12.5)),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            pill('${it['source_label']}', it['editable'] == true ? sGood : sMuted, it['editable'] == true ? const Color(0xFFE7F6EF) : const Color(0xFFEEF3F1)),
                          ]),
                          onTap: it['editable'] == true ? () => _edit(it) : null,
                        ),
                      );
                    },
                  ),
                ),
        ),
      ]),
    );
  }
}

/// Add or edit one of Saola's own entries. With [nameKey], it adopts a shop's name
/// (creates the entry and links every product with that name to it).
class CatalogueEntryForm extends StatefulWidget {
  const CatalogueEntryForm({super.key, required this.api, this.item, this.nameKey, this.name});

  final ApiClient api;
  final Map<String, dynamic>? item;
  final String? nameKey;
  final String? name;

  @override
  State<CatalogueEntryForm> createState() => _CatalogueEntryFormState();
}

class _CatalogueEntryFormState extends State<CatalogueEntryForm> {
  late final _name = TextEditingController(text: '${widget.item?['name'] ?? widget.name ?? ''}');
  late final _ingredient = TextEditingController(text: '${widget.item?['ingredient'] ?? ''}');
  late final _strength = TextEditingController(text: '${widget.item?['strength'] ?? ''}');
  late final _form = TextEditingController(text: '${widget.item?['form'] ?? ''}');
  late String _aina = widget.item?['category'] == 'Vifaa tiba' ? 'kifaa' : 'dawa';
  bool _anyway = false;
  bool _saving = false;
  String? _error;
  bool _exists = false;

  @override
  void dispose() {
    for (final c in [_name, _ingredient, _strength, _form]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => (_saving = true, _error = null));
    final body = {
      'name': _name.text.trim(),
      'ingredient': _ingredient.text.trim(),
      'strength': _strength.text.trim(),
      'form': _form.text.trim(),
      'aina': _aina,
      if (_anyway) 'anyway': true,
      if (widget.nameKey != null) 'key': widget.nameKey,
    };
    try {
      if (widget.nameKey != null) {
        await widget.api.post('saola/shop-names/adopt', body);
      } else if (widget.item != null) {
        await widget.api.patch('saola/catalogue/${widget.item!['id']}', body);
      } else {
        await widget.api.post('saola/catalogue', body);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => (_error = e.message, _exists = e.code == 'exists'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: widget.nameKey != null ? tr('Ongeza kwenye orodha') : (widget.item == null ? tr('Dawa au kifaa kipya') : tr('Badilisha')),
      note: widget.nameKey != null ? tr('Bidhaa zote za maduka zenye jina hili zitaunganishwa nayo. Majina yao hayabadiliki.') : tr('Kila duka litaiona kwenye orodha.'),
      action: tr('Hifadhi'),
      onAction: _save,
      busy: _saving,
      error: _error,
      children: [
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: [ButtonSegment(value: 'dawa', label: Text(tr('Dawa'))), ButtonSegment(value: 'kifaa', label: Text(tr('Kifaa tiba')))],
          selected: {_aina},
          onSelectionChanged: (v) => setState(() => _aina = v.first),
        ),
        formLabel(tr('Jina')),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: formBox(tr('mfano Paracetamol'))),
        formLabel(tr('Kiambato (si lazima)')),
        TextField(controller: _ingredient, decoration: formBox(tr('mfano Paracetamol'))),
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [formLabel(tr('Nguvu')), TextField(controller: _strength, decoration: formBox('500 mg'))])),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [formLabel(tr('Umbo')), TextField(controller: _form, decoration: formBox(tr('kidonge')))])),
        ]),
        if (_exists)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _anyway,
            onChanged: (v) => setState(() => _anyway = v == true),
            title: Text(tr('Ongeza hata hivyo (ni tofauti kweli)')),
          ),
      ],
    );
  }
}

class SaolaShopNamesScreen extends StatefulWidget {
  const SaolaShopNamesScreen({super.key, required this.session});

  final Session session;

  @override
  State<SaolaShopNamesScreen> createState() => _SaolaShopNamesScreenState();
}

class _SaolaShopNamesScreenState extends State<SaolaShopNamesScreen> {
  List<Map<String, dynamic>>? _groups;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.get('saola/shop-names') as Map<String, dynamic>;
      if (mounted) setState(() => (_groups = ((d['groups'] as List?) ?? const []).cast<Map<String, dynamic>>(), _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _toast(String m, {bool error = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? sBad : null));

  Future<void> _adopt(Map<String, dynamic> g) async {
    final ok = await FormSheet.open<bool>(context, CatalogueEntryForm(api: _api, nameKey: '${g['key']}', name: '${g['name']}'));
    if (ok == true) {
      _toast(tr('Imeongezwa kwenye orodha na kuunganishwa.'));
      _load();
    }
  }

  Future<void> _link(Map<String, dynamic> g) async {
    final picked = await showModalBottomSheet<(int, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _EntryPicker(api: _api, start: '${g['name']}'),
    );
    if (picked == null) return;
    try {
      final r = await _api.post('saola/shop-names/link', {'key': g['key'], 'catalogue_item_id': picked.$1, 'variant': picked.$2}) as Map<String, dynamic>;
      _toast('${r['message']}');
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  Future<void> _dismiss(Map<String, dynamic> g) async {
    try {
      final r = await _api.post('saola/shop-names/dismiss', {'key': g['key']}) as Map<String, dynamic>;
      _toast('${r['message']}');
      _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _groups;
    return Scaffold(
      backgroundColor: sBg,
      appBar: AppBar(backgroundColor: sBg, title: Text(tr('Majina ya maduka'))),
      body: g == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : g.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('Hakuna jina linalosubiri. Bidhaa zote za maduka ziko kwenye orodha.'), textAlign: TextAlign.center)))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(tr('Bidhaa ambazo maduka yaliandika yenyewe, nje ya orodha. Kuunganisha hakubadilishi jina la bidhaa ya duka.'),
                        style: const TextStyle(color: sMuted, fontSize: 12.5)),
                  ),
                  for (final x in g)
                    sCard(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        Text(tr('Maduka :s · bidhaa :p', {'s': x['shops'], 'p': x['products']}), style: const TextStyle(color: sMuted, fontSize: 12.5)),
                        Row(children: [
                          TextButton(onPressed: () => _adopt(x), child: Text(tr('Ongeza'))),
                          TextButton(onPressed: () => _link(x), child: Text(tr('Unganisha'))),
                          const Spacer(),
                          TextButton(onPressed: () => _dismiss(x), style: TextButton.styleFrom(foregroundColor: sMuted), child: Text(tr('Puuza'))),
                        ]),
                      ]),
                    ),
                ]),
    );
  }
}

/// Search the catalogue and pick an entry and its variant (strength/form).
class _EntryPicker extends StatefulWidget {
  const _EntryPicker({required this.api, required this.start});

  final ApiClient api;
  final String start;

  @override
  State<_EntryPicker> createState() => _EntryPickerState();
}

class _EntryPickerState extends State<_EntryPicker> {
  late final _q = TextEditingController(text: widget.start);
  Timer? _debounce;
  List<Map<String, dynamic>> _found = const [];

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    try {
      final r = await widget.api.get('saola/catalogue/search', query: {'q': _q.text.trim()}) as List;
      if (mounted) setState(() => _found = r.cast<Map<String, dynamic>>());
    } on ApiException {
      // keep the last results
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _q,
              autofocus: true,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), _search);
              },
              decoration: InputDecoration(hintText: tr('Tafuta kwenye orodha'), prefixIcon: const Icon(Icons.search_rounded), isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final it in _found)
                for (final v in ((it['variants'] as List?) ?? const []).cast<Map<String, dynamic>>())
                  ListTile(
                    title: Text('${v['name']}'),
                    subtitle: Text('${it['source']}'),
                    trailing: const Icon(Icons.link_rounded),
                    onTap: () => Navigator.of(context).pop(((it['id'] as num).toInt(), '${v['label']}')),
                  ),
              if (_found.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr('Andika angalau herufi 2.'), textAlign: TextAlign.center)),
            ]),
          ),
        ]),
      ),
    );
  }
}
