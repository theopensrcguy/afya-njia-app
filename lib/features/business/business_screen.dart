import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/loader.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import '../../core/units.dart';
import '../../models/product.dart';
import '../billing/pay_dialog.dart';
import '../insights/insight_parts.dart';
import '../transfers/chain_screen.dart';
import '../transfers/my_shops_screen.dart';
import 'offer_sheet.dart';

/// v0.62 "Biashara yangu": one place for an owner's business (it was two:
/// "Maduka yote" to compare, "Maduka yangu" to switch).
///
///   Muhtasari  how each branch is doing over time (owners of 2+ open branches)
///   Matawi     the business and its branches: open one, pay, hand it over, close or reopen it
///   Uhamisho   stock between any two branches, either way
///   Historia   the dated record: opened, closed, reopened, ownership offered / accepted
///
/// Staff in several shops (not owners) keep "Maduka yangu" for switching.
class BusinessScreen extends StatefulWidget {
  const BusinessScreen({super.key, required this.session, this.initialTab});

  final Session session;
  final String? initialTab;

  @override
  State<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends State<BusinessScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  late String _tab = widget.initialTab ?? UiMemory.get('biz.tab', 'matawi');
  int _shopsKey = 0;

  ApiClient get _api => widget.session.api;
  bool get _chain => _d?['has_chain'] == true;
  bool get _owner => _d?['is_owner'] == true;

  List<(String, String)> get _tabs => [
        if (_chain) ('muhtasari', tr('Muhtasari')),
        ('matawi', tr('Matawi')),
        if (_chain) ('uhamisho', tr('Uhamisho')),
        if (_owner) ('historia', tr('Historia')),
      ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = (await _api.get('business') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _d = d;
        _error = null;
        if (!_tabs.any((t) => t.$1 == _tab)) _tab = _chain ? 'muhtasari' : 'matawi';
        _shopsKey++;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _pick(String t) {
    setState(() => _tab = t);
    UiMemory.set('biz.tab', t);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final tree = (d?['tree'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const T('Biashara yangu', style: TextStyle(fontWeight: FontWeight.w800)),
          if (tree != null)
            Text('${(tree['business'] as Map)['name']} · ${tr('matawi :n', {'n': asInt(tree['open'])})}',
                style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
        ]),
      ),
      body: d == null
          ? Center(child: _error != null ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)) : const AfyaLoader())
          : Column(children: [
              if (_tabs.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SlidingSegments<String>(
                    values: [for (final t in _tabs) t.$1],
                    labels: [for (final t in _tabs) t.$2],
                    selected: _tab,
                    height: 42,
                    fontSize: 13,
                    onChanged: _pick,
                  ),
                ),
              Expanded(
                child: switch (_tab) {
                  'muhtasari' => _Performance(session: widget.session, onOpen: _openBranch),
                  'uhamisho' => _Transfer(session: widget.session, branches: _openBranches()),
                  'historia' => _History(api: _api),
                  _ => RefreshIndicator(onRefresh: _load, child: _matawi(d, tree)),
                },
              ),
            ]),
    );
  }

  List<Map<String, dynamic>> _openBranches() =>
      (((_d?['tree'] as Map?)?['branches'] as List?) ?? const []).cast<Map<String, dynamic>>().where((b) => b['closed'] != true).toList();

  // ------------------------------------------------------------ Matawi

  Widget _matawi(Map<String, dynamic> d, Map<String, dynamic>? tree) {
    final offers = ((d['offers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final branches = ((tree?['branches'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
      for (final o in offers) _offerToMe(o),
      if (tree != null) ...[
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Column(children: [
            _node(
              icon: Icons.account_balance_rounded,
              color: kDeep,
              title: '${(tree['business'] as Map)['name']}',
              sub: tr('Biashara · mmiliki: :name', {'name': (tree['business'] as Map)['owner']}),
              trailing: tree['warehouse'] == null
                  ? TextButton(onPressed: _addWarehouse, child: Text(tr('+ Ghala'), style: const TextStyle(fontWeight: FontWeight.w800)))
                  : null,
            ),
            if (tree['warehouse'] is Map) _warehouse((tree['warehouse'] as Map).cast<String, dynamic>()),
            for (final b in branches) ...[
              _branch(b),
              AnimatedSize(
                duration: Motion.of(context, Motion.base),
                alignment: Alignment.topCenter,
                child: b['offer'] != null ? _pendingOffer(b) : b['offer_ended'] != null ? _endedOffer(b) : const SizedBox(width: double.infinity),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 18),
      ],
      MyShopsScreen(key: ValueKey(_shopsKey), session: widget.session, embedded: true, hideOwned: tree != null),
    ]);
  }

  Widget _node({required IconData icon, required Color color, required String title, required String sub, Widget? trailing, bool child = false, bool dim = false, VoidCallback? onTap}) {
    final row = Opacity(
      opacity: dim ? .55 : 1,
      child: Padding(
        padding: EdgeInsets.fromLTRB(child ? 26 : 0, 10, 0, 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kMuted)),
            ]),
          ),
          ?trailing,
        ]),
      ),
    );
    final framed = child
        ? Stack(children: [
            Positioned(
              left: 8,
              top: 0,
              height: 30,
              width: 14,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: const Color(0xFFD5E2DC), width: 2), bottom: BorderSide(color: const Color(0xFFD5E2DC), width: 2)),
                  borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(8)),
                ),
              ),
            ),
            row,
          ])
        : row;
    return onTap == null ? framed : InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: framed);
  }

  Widget _branch(Map<String, dynamic> b) {
    final closed = b['closed'] == true;
    final idx = b['color'] as num?;
    final color = closed || idx == null ? const Color(0xFFB9C8C2) : branchColors[idx.toInt() % branchColors.length];
    final sub = [
      if ((b['location'] ?? '').toString().isNotEmpty) '${b['location']}',
      if (closed)
        tr('imefungwa :d', {'d': _date(b['closed_at'])})
      else
        tr('mauzo siku 30: :a', {'a': groupDigits(asInt(b['sales_30']))}),
      tr('watu :n', {'n': asInt(b['staff'])}),
      // v0.63 the branch's stores, when it has more than its counter.
      if (!closed && ((b['stores'] as List?) ?? const []).length > 1)
        ((b['stores'] as List).cast<Map>().map((s) => '${s['name']}').join(' + ')),
    ].join(' · ');
    return _node(
      icon: Icons.storefront_rounded,
      color: color,
      title: '${b['name']}',
      sub: sub,
      child: true,
      dim: closed,
      trailing: b['current'] == true
          ? chipLabel(tr('uko hapa'), primarySoft, primaryStrong)
          : closed
              ? chipLabel(tr('imefungwa'), const Color(0xFFEEF4F1), kMuted)
              : const Icon(Icons.chevron_right_rounded, color: kMuted),
      onTap: () => _branchSheet(b),
    );
  }

  /// v0.63 the business's ghala: receives and supplies the branches, never sells, no licence, not billed.
  Widget _warehouse(Map<String, dynamic> w) => _node(
        icon: Icons.warehouse_rounded,
        color: const Color(0xFF8A6A35),
        title: '${w['name']}',
        sub: [
          tr('ghala'),
          tr('hisa :a', {'a': groupDigits(asInt(w['stock_value']))}),
          tr('haliuzi · halihitaji leseni'),
        ].join(' · '),
        child: true,
        trailing: w['current'] == true ? chipLabel(tr('uko hapa'), primarySoft, primaryStrong) : const Icon(Icons.chevron_right_rounded, color: kMuted),
        onTap: w['current'] == true ? null : () => _openBranch(asInt(w['user_id']), '${w['name']}'),
      );

  Future<void> _addWarehouse() async {
    final ok = await confirmDialog(context,
        title: tr('Ghala la biashara'),
        message: tr('Mahali pa kuhifadhi mzigo mkubwa: linapokea kutoka kwa wasambazaji na kusambaza kwa matawi yako. Haliuzi, halihitaji leseni, na halilipiwi.'),
        confirm: tr('Endelea'));
    if (ok != true || !mounted) return;
    final name = await askText(context, title: tr('Jina la ghala'), label: tr('Jina'), initial: tr('Ghala'), confirm: tr('Endelea'), required: true);
    if (name == null || name.isEmpty || !mounted) return;
    final pin = await askPin(context, title: tr('Ongeza ghala'), message: tr('Weka PIN yako kuthibitisha.'));
    if (pin == null) return;
    try {
      await _api.post('business/warehouse', {'name': name, 'pin': pin});
      _toast(tr('Ghala limeongezwa. Fungua ghala kuingiza mzigo wake.'));
      _load();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  // v0.66.10 a handover as it goes in real life: waiting (send again, change
  // number, stop), and how it ended when it didn't happen, until "Sawa".
  Widget _offerBox({required Color bg, required Color fg, required IconData icon, required String title, required String sub, required List<Widget> actions}) =>
      Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(26, 2, 0, 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg))),
          ]),
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: Text(sub, style: TextStyle(fontSize: 12.5, color: fg.withValues(alpha: .8), height: 1.35)),
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 6),
              child: Wrap(spacing: 4, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ),
        ]),
      );

  Widget _pendingOffer(Map<String, dynamic> b) {
    final o = (b['offer'] as Map).cast<String, dynamic>();
    final days = asInt(o['days_left']);
    return _offerBox(
      bg: infoSoft,
      fg: infoBlue,
      icon: Icons.hourglass_top_rounded,
      title: tr('Inamsubiri :name akubali', {'name': o['to_name']}),
      sub: [
        '${o['phone_hint'] ?? o['to_phone']}',
        days == 1 ? tr('imebaki siku 1') : tr('imebaki siku :n', {'n': days}),
        tr('mpaka :d', {'d': _date(o['expires_at'])}),
      ].join(' · '),
      actions: [
        FilledButton(onPressed: () => _resendOffer(o, b, expired: false), style: _smallBtn, child: const T('Tuma tena')),
        TextButton(onPressed: () => _changeOfferPhone(o), child: const T('Badili namba')),
        TextButton(onPressed: () => _stopOffer(o, b), style: TextButton.styleFrom(foregroundColor: dangerRed), child: const T('Sitisha')),
      ],
    );
  }

  Widget _endedOffer(Map<String, dynamic> b) {
    final o = (b['offer_ended'] as Map).cast<String, dynamic>();
    final dismiss = TextButton(onPressed: () => _dismissOffer(o), child: const T('Sawa'));
    final stillYours = tr('Duka bado ni lako. Hakuna kilichobadilika.');
    return switch (o['state']) {
      'declined' => _offerBox(
          bg: dangerSoft,
          fg: dangerRed,
          icon: Icons.close_rounded,
          title: tr(':name amekataa · :d', {'name': o['to_name'], 'd': _date(o['at'])}),
          sub: stillYours,
          actions: [
            FilledButton(onPressed: () => _handoverAgain(b, o), style: _smallBtn, child: const T('Mpe mtu mwingine')),
            dismiss,
          ],
        ),
      'expired' => _offerBox(
          bg: warnSoft,
          fg: warnAmber,
          icon: Icons.timer_off_outlined,
          title: tr('Muda umeisha · :d', {'d': _date(o['at'])}),
          sub: tr(':name hakukubali ndani ya siku 7. Duka bado ni lako.', {'name': o['to_name']}),
          actions: [
            FilledButton(onPressed: () => _resendOffer(o, b, expired: true), style: _smallBtn, child: const T('Tuma tena')),
            TextButton(onPressed: () => _handoverAgain(b, o), child: const T('Mtu mwingine')),
            dismiss,
          ],
        ),
      _ => _offerBox(
          bg: const Color(0xFFF1F4F3),
          fg: kMuted,
          icon: Icons.do_not_disturb_on_outlined,
          title: tr('Umesitisha makabidhiano · :d', {'d': _date(o['at'])}),
          sub: tr(':name ameshajulishwa kwa SMS. Ipo pia kwenye Historia.', {'name': o['to_name']}),
          actions: [dismiss],
        ),
    };
  }

  static final _smallBtn = FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14));

  Future<void> _offerCall(Future<dynamic> Function() call, String done) async {
    try {
      await call();
      _toast(done);
      _load();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  /// Still waiting: a fresh link to the same number. Expired: 7 more days, with the PIN.
  Future<void> _resendOffer(Map<String, dynamic> o, Map<String, dynamic> b, {required bool expired}) async {
    if (!expired) {
      return _offerCall(() => _api.post('business/offers/${o['id']}/resend', {}), tr('Kiungo kipya kimetumwa kwa :phone.', {'phone': o['phone_hint'] ?? ''}));
    }
    final pin = await askPin(context,
        title: tr('Tuma tena kwa :name', {'name': o['to_name']}), message: tr('Atapata kiungo kipya cha siku 7. Weka PIN yako kuthibitisha.'));
    if (pin == null) return;
    await _offerCall(() => _api.post('business/offers/${o['id']}/resend', {'pin': pin}), tr('Imetumwa tena. Ana siku 7.'));
  }

  Future<void> _stopOffer(Map<String, dynamic> o, Map<String, dynamic> b) async {
    final ok = await confirmDialog(context,
        title: tr('Sitisha makabidhiano?'),
        message: tr(':shop inabaki yako. Kiungo alichopewa :name kitaacha kufanya kazi, na atapata SMS kumjulisha.', {'shop': b['name'], 'name': o['to_name']}),
        confirm: tr('Ndiyo, sitisha'),
        danger: true);
    if (ok != true) return;
    await _offerCall(() => _api.delete('business/offers/${o['id']}'), tr('Makabidhiano yamesitishwa. :shop bado ni yako.', {'shop': b['name']}));
  }

  Future<void> _dismissOffer(Map<String, dynamic> o) async {
    try {
      await _api.post('business/offers/${o['id']}/dismiss', {});
      _load();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  /// "Mpe mtu mwingine": the handover form again; the old notice goes once it's sent.
  Future<void> _handoverAgain(Map<String, dynamic> b, Map<String, dynamic> o) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => HandoverScreen(api: _api, branch: b)));
    if (sent == true) _load();
  }

  /// v0.65 wrong number: send it to the right one; the old link stops working.
  Future<void> _changeOfferPhone(Map<String, dynamic> o) async {
    final phone = await askText(context,
        title: tr('Tuma kwa namba nyingine'),
        message: tr('Kiungo cha zamani kinaacha kufanya kazi mara moja, na siku 7 zinaanza upya.'),
        label: tr('Namba sahihi'),
        confirm: tr('Endelea'),
        required: true);
    if (phone == null || phone.trim().isEmpty || !mounted) return;
    final pin = await askPin(context, title: tr('Thibitisha kwa PIN yako'));
    if (pin == null) return;
    try {
      await _api.patch('business/offers/${o['id']}', {'phone': phone.trim(), 'pin': pin});
      _toast(tr('Imetumwa kwa namba mpya.'));
      _load();
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Widget _offerToMe(Map<String, dynamic> o) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(':from anakukabidhi :shop', {'from': o['from'] ?? '', 'shop': o['shop']}), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
          const SizedBox(height: 2),
          Text(tr('Sababu: :r', {'r': o['reason_label']}), style: const TextStyle(fontSize: 12.5, color: kMuted)),
          // v0.65 what I'd take on, before I answer
          if (o['summary'] is Map)
            Text(tr('Hisa :a · siku :n zimebaki', {'a': formatTsh(asInt((o['summary'] as Map)['stock_cost'])), 'n': asInt(o['days_left'])}),
                style: const TextStyle(fontSize: 12.5, color: kMuted)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  try {
                    await _api.post('business/offers/${o['id']}/decline', {});
                    _toast(tr('Umekataa.'));
                    _load();
                  } on ApiException catch (e) {
                    _toast(e.message);
                  }
                },
                child: const T('Kataa'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () async {
                  final pin = await askPin(context, title: tr('Kubali umiliki wa :shop', {'shop': o['shop']}),
                      message: tr('Unakuwa mmiliki: leseni, hisa, mauzo, madeni ya wateja, wafanyakazi na malipo vinakuwa chini yako.'));
                  if (pin == null) return;
                  try {
                    await _api.post('business/offers/${o['id']}/accept', {'pin': pin});
                    await widget.session.refreshMe();
                    _toast(tr('Sasa wewe ni mmiliki wa :shop.', {'shop': o['shop']}));
                    _load();
                  } on ApiException catch (e) {
                    _toast(e.message);
                  }
                },
                child: const T('Kubali'),
              ),
            ),
          ]),
          TextButton(
            onPressed: () async {
              if (await showOfferSheet(context, widget.session, o)) _load();
            },
            child: Text(tr('Angalia kwa undani')),
          ),
        ]),
      );

  static String _date(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    return d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  Future<void> _openBranch(int userId, String name) async {
    final nav = Navigator.of(context);
    try {
      await widget.session.switchShop(userId);
      nav.popUntil((r) => r.isFirst);
      _toast(tr('Sasa uko :shop.', {'shop': name}));
    } on ApiException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _branchSheet(Map<String, dynamic> b) async {
    final closed = b['closed'] == true;
    final subscription = (b['subscription'] as Map?)?.cast<String, dynamic>();
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheet) {
        Widget item(String key, IconData icon, String title, String? sub, {Color color = kInk}) => ListTile(
              leading: Icon(icon, color: color),
              title: Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
              subtitle: sub == null ? null : Text(sub),
              onTap: () => Navigator.of(sheet).pop(key),
            );
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Text('${b['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            if (b['current'] != true) item('open', Icons.login_rounded, tr('Fungua tawi hili'), tr('Badili duka bila kutoka')),
            if (!closed && _chain) item('move', Icons.swap_horiz_rounded, tr('Hamisha hisa'), tr('Kwenda au kutoka tawi jingine')),
            if (!closed && b['can_pay_online'] == true && payInAppAllowed)
              item('pay', Icons.payments_outlined, tr('Lipia tawi hili'), subscription?['message'] as String?),
            if (!closed && b['offer'] == null) item('handover', Icons.person_add_alt_1_rounded, tr('Hamisha umiliki'), tr('Umeuza duka, au unamkabidhi mtu mwingine')),
            if (closed && b['can_reopen'] == true) item('reopen', Icons.restart_alt_rounded, tr('Fungua tena'), tr('Wafanyakazi wataweza kuingia tena')),
            if (!closed) item('close', Icons.power_settings_new_rounded, tr('Funga tawi'), tr('Kumbukumbu zinabaki; unaweza kulifungua tena'), color: dangerRed),
            const SizedBox(height: 8),
          ]),
        );
      },
    );
    if (pick == null || !mounted) return;
    final pid = asInt(b['pharmacy_id']);
    switch (pick) {
      case 'open':
        await _openBranch(asInt(b['user_id']), '${b['name']}');
      case 'move':
        UiMemory.set('biz.from', pid);
        _pick('uhamisho');
      case 'pay':
        final paid = await payForShop(context, api: _api, placeId: asInt(b['user_id']), shopName: '${b['name']}');
        if (paid) _load();
      case 'handover':
        final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => HandoverScreen(api: _api, branch: b)));
        if (sent == true) _load();
      case 'close':
        final reason = await _closeAsk('${b['name']}');
        if (reason == null || !mounted) return;
        final pin = await askPin(context, title: tr('Funga :shop', {'shop': b['name']}));
        if (pin == null) return;
        try {
          await _api.post('business/branches/$pid/close', {'reason': reason.isEmpty ? null : reason, 'pin': pin});
          _toast(tr(':shop limefungwa.', {'shop': b['name']}));
          _load();
        } on ApiException catch (e) {
          _toast(e.message);
        }
      case 'reopen':
        final pin = await askPin(context, title: tr('Fungua :shop tena', {'shop': b['name']}));
        if (pin == null) return;
        try {
          await _api.post('business/branches/$pid/reopen', {'pin': pin});
          _toast(tr(':shop limefunguliwa tena.', {'shop': b['name']}));
          _load();
        } on ApiException catch (e) {
          _toast(e.message);
        }
    }
  }

  /// Closing, said plainly first; returns the reason ('' = none) or null to stop.
  Future<String?> _closeAsk(String shop) {
    final reason = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Funga :shop?', {'shop': shop})),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const T('Mauzo yanasimama, wafanyakazi hawaingii tena, malipo ya Saola yanasimama. Kumbukumbu zote zinabaki kwa ripoti na TRA, na unaweza kulifungua tena ndani ya siku 90. Hisa iliyobaki: ihamishe kwanza tawi jingine.',
              style: TextStyle(fontSize: 13.5, height: 1.45)),
          const SizedBox(height: 12),
          TextField(controller: reason, maxLength: 255, decoration: InputDecoration(labelText: tr('Sababu (si lazima)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(), child: const T('Ghairi')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: dangerRed),
            onPressed: () => Navigator.of(d).pop(reason.text.trim()),
            child: const T('Endelea'),
          ),
        ],
      ),
    );
  }
}

/// A small rounded label.
Widget chipLabel(String text, Color bg, Color fg) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg)),
    );

/// The person's PIN, to confirm something that can't be taken back lightly.
Future<String?> askPin(BuildContext context, {required String title, String? message}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (message != null) ...[Text(message, style: const TextStyle(fontSize: 13.5, height: 1.45)), const SizedBox(height: 12)],
        TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, letterSpacing: 12),
          decoration: InputDecoration(labelText: tr('PIN yako'), counterText: ''),
          onSubmitted: (v) => v.length == 4 ? Navigator.of(d).pop(v) : null,
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const T('Ghairi')),
        FilledButton(onPressed: () => c.text.length == 4 ? Navigator.of(d).pop(c.text) : null, child: const T('Thibitisha')),
      ],
    ),
  );
}

// ------------------------------------------------------------------ Muhtasari

class _Performance extends StatefulWidget {
  const _Performance({required this.session, required this.onOpen});

  final Session session;
  final Future<void> Function(int userId, String name) onOpen;

  @override
  State<_Performance> createState() => _PerformanceState();
}

class _PerformanceState extends State<_Performance> {
  int _days = UiMemory.get('biz.days', 30);

  @override
  Widget build(BuildContext context) {
    return CachedJson(
      api: widget.session.api,
      path: 'business/performance',
      query: {'siku': '$_days'},
      skeleton: ListView(padding: const EdgeInsets.all(16), children: const [CardSkeleton(height: 200), SizedBox(height: 12), CardSkeleton(), SizedBox(height: 12), CardSkeleton()]),
      builder: (context, d, reload) {
        final branches = ((d['branches'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final t = (d['totals'] as Map?) ?? const {};
        final labels = ((d['labels'] as List?) ?? const []).map((e) => '$e').toList();
        final watch = (d['watch'] as Map?)?.cast<String, dynamic>();
        // The same colour for a branch everywhere (the server says which, as on Matawi).
        Color colorOf(Map b) => branchColors[asInt(b['color']) % branchColors.length];
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 28), children: [
            // One sliding switch: it shrinks the text to fit, never overflows (v0.62.1).
            SlidingSegments<int>(
              values: const [7, 30, 90, 365],
              labels: [tr('Wiki'), tr('Siku 30'), tr('Miezi 3'), tr('Mwaka')],
              selected: _days,
              height: 40,
              fontSize: 13,
              onChanged: (v) {
                setState(() => _days = v);
                UiMemory.set('biz.days', v);
              },
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: kDeep, borderRadius: BorderRadius.circular(26)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Mauzo ya biashara, siku :n', {'n': _days}), style: const TextStyle(fontSize: 13, color: Color(0xFFB7D3C9))),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: CountUp(value: asInt(t['sales']), format: formatTsh, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerLeft, child: DeltaBadge(delta: t['growth'] as num?, than: tr('kuliko siku :n zilizopita', {'n': _days}), onDark: true)),
                const SizedBox(height: 16),
                Row(children: [
                  _stat(tr('Faida'), asInt(t['profit'])),
                  _stat(tr('Idadi ya mauzo'), asInt(t['count'])),
                  _stat(tr('Wastani'), asInt(t['average'])),
                ]),
              ]),
            ),
            if (watch != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(20)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${watch['text']}', style: const TextStyle(fontSize: 13.5, color: warnAmber, fontWeight: FontWeight.w700, height: 1.4)),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed: () => widget.onOpen(asInt(watch['user_id']), '${watch['name']}'),
                      child: Text(tr('Fungua :shop', {'shop': watch['name']})),
                    ),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            InsightCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardTitle(tr('Mwenendo wa matawi')),
                const SizedBox(height: 12),
                SizedBox(
                  height: 140,
                  child: CustomPaint(
                    painter: _LinesPainter([for (final b in branches) (((b['series'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList(), colorOf(b))]),
                    size: Size.infinite,
                  ),
                ),
                const SizedBox(height: 6),
                if (labels.isNotEmpty)
                  Row(children: [
                    Text(labels.first, style: const TextStyle(fontSize: 11, color: kMuted)),
                    const Spacer(),
                    Text(labels[labels.length ~/ 2], style: const TextStyle(fontSize: 11, color: kMuted)),
                    const Spacer(),
                    Text(labels.last, style: const TextStyle(fontSize: 11, color: kMuted)),
                  ]),
                const SizedBox(height: 8),
                Wrap(spacing: 14, runSpacing: 6, children: [
                  for (final b in branches)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 9, height: 9, decoration: BoxDecoration(color: colorOf(b), borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 6),
                      Text('${b['name']}', style: const TextStyle(fontSize: 12.5, color: kInk)),
                    ]),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            InsightCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardTitle(tr('Matawi kwa ubora')),
                const SizedBox(height: 2),
                const T('Mauzo, ukuaji, faida, siku hisa itadumu, na zilizoisha', style: TextStyle(fontSize: 12.5, color: kMuted)),
                for (var i = 0; i < branches.length; i++) _rank(i + 1, branches[i], colorOf(branches[i])),
              ]),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChainScreen(session: widget.session))),
              icon: const Icon(Icons.today_rounded),
              label: const T('Leo, kila tawi: zilizoisha, madeni na hamisha'),
            ),
          ]),
        );
      },
    );
  }

  Widget _stat(String label, int v) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: Color(0xFFB7D3C9))),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(groupDigits(v), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white))),
        ]),
      );

  Widget _rank(int n, Map<String, dynamic> b, Color color) {
    final days = b['stock_days'] as num?;
    final out = asInt(b['out']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEF4F1)))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xFFEEF4F1), borderRadius: BorderRadius.circular(9)),
            child: Text('$n', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          ),
          const SizedBox(width: 10),
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 8),
          Expanded(child: Text('${b['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk))),
          Text(groupDigits(asInt(b['sales'])), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
        ]),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 36),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            DeltaBadge(delta: b['growth'] as num?),
            if (b['margin'] != null) chipLabel(tr('faida :p%', {'p': b['margin']}), const Color(0xFFEEF4F1), kMuted),
            if (days != null) chipLabel(tr('siku :n za hisa', {'n': days}), days > 60 ? warnSoft : const Color(0xFFEEF4F1), days > 60 ? warnAmber : kMuted),
            chipLabel(tr('zimeisha :n', {'n': out}), out > 9 ? dangerSoft : const Color(0xFFEEF4F1), out > 9 ? dangerRed : kMuted),
            if (b['best'] == true) chipLabel(tr('Bora'), kGoodSoft, kGood),
            if (asInt(b['falling_weeks']) > 0) chipLabel(tr('Inashuka wiki 3'), warnSoft, warnAmber),
          ]),
        ),
      ]),
    );
  }
}

/// One line per branch, on one scale, so they compare.
class _LinesPainter extends CustomPainter {
  _LinesPainter(this.lines);

  final List<(List<double>, Color)> lines;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xFFEEF2F0)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final top = lines.fold<double>(1, (a, l) => math.max(a, l.$1.fold<double>(0, math.max)));
    for (final (v, c) in lines) {
      if (v.length < 2) continue;
      final p = Path();
      for (var i = 0; i < v.length; i++) {
        final x = size.width * i / (v.length - 1);
        final y = size.height - 4 - (v[i] / top) * (size.height - 8);
        i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      canvas.drawPath(
        p,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter old) => old.lines != lines;
}

// ------------------------------------------------------------------ Uhamisho

class _Transfer extends StatefulWidget {
  const _Transfer({required this.session, required this.branches});

  final Session session;
  final List<Map<String, dynamic>> branches;

  @override
  State<_Transfer> createState() => _TransferState();
}

class _TransferState extends State<_Transfer> {
  late int _from;
  late int _to;
  List<Map<String, dynamic>>? _items;
  final _qty = <int, int>{};
  String _q = '';
  bool _busy = false;
  final _note = TextEditingController();

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    final here = widget.branches.firstWhere((b) => b['current'] == true, orElse: () => widget.branches.first);
    final other = widget.branches.firstWhere((b) => b['pharmacy_id'] != here['pharmacy_id'], orElse: () => here);
    final asked = UiMemory.get<int?>('biz.from', null);
    UiMemory.set('biz.from', null);
    final hereId = asInt(here['pharmacy_id']);
    final otherId = asInt(other['pharmacy_id']);
    // "Hamisha hisa" from a branch: that branch gives (to where I am, or the other one if it's mine);
    // else the other branch gives to where I am ("Omba kutoka").
    _from = asked ?? otherId;
    _to = _from == hereId ? otherId : hereId;
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String _name(int id) => '${widget.branches.firstWhere((b) => asInt(b['pharmacy_id']) == id, orElse: () => const {'name': ''})['name']}';

  Future<void> _load() async {
    setState(() {
      _items = null;
      _qty.clear();
    });
    if (_from == _to) return setState(() => _items = []);
    try {
      final r = (await _api.get('business/transfer-options', query: {'from': '$_from', 'to': '$_to'}) as Map).cast<String, dynamic>();
      if (mounted) setState(() => _items = ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>());
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _items = []);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _send() async {
    final items = [for (final e in _qty.entries) if (e.value > 0) {'product_id': e.key, 'quantity': e.value}];
    if (items.isEmpty) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _api.post('business/transfers', {'from_pharmacy_id': _from, 'to_pharmacy_id': _to, 'items': items, 'note': _note.text.trim().isEmpty ? null : _note.text.trim()});
      messenger.showSnackBar(SnackBar(content: Text(tr('Uhamisho umetumwa. :to watathibitisha wakiupokea.', {'to': _name(_to)}))));
      _note.clear();
      _load();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _place(String label, int id, ValueChanged<int> set) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          decoration: BoxDecoration(color: const Color(0xFFF4F8F6), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w700)),
            DropdownButton<int>(
              value: id,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk),
              items: [for (final b in widget.branches) DropdownMenuItem(value: asInt(b['pharmacy_id']), child: Text('${b['name']}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                if (v == null) return;
                set(v);
                _load();
              },
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final items = (_items ?? const <Map<String, dynamic>>[]).where((i) => _q.isEmpty || '${i['name']}'.toLowerCase().contains(_q)).toList();
    final chosen = _qty.values.where((v) => v > 0).length;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          InsightCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _place(tr('KUTOKA'), _from, (v) => _from = v),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: IconButton.outlined(
                    tooltip: tr('Geuza'),
                    onPressed: () {
                      tick();
                      final a = _from;
                      _from = _to;
                      _to = a;
                      _load();
                    },
                    icon: const Icon(Icons.swap_horiz_rounded, color: brandGreen),
                  ),
                ),
                _place(tr('KWENDA'), _to, (v) => _to = v),
              ]),
              const SizedBox(height: 10),
              const T('Pande zote mbili: tawi linalotoa linaidhinisha (wewe ni mmiliki wa yote), linalopokea linathibitisha kupokea.',
                  style: TextStyle(fontSize: 12.5, color: kMuted, height: 1.4)),
            ]),
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: InputDecoration(
              hintText: tr('Tafuta bidhaa'),
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          if (_items == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_from == _to)
            const Padding(padding: EdgeInsets.all(24), child: T('Chagua matawi mawili tofauti.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)))
          else if (items.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: T('Hakuna bidhaa yenye hisa kwenye tawi linalotoa.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
              child: Text(tr('ZILIZOISHA AU CHACHE :shop ZIKO JUU', {'shop': _name(_to).toUpperCase()}),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: kMuted, letterSpacing: .4)),
            ),
            for (final i in items) _line(i),
          ],
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _note,
                maxLength: 255,
                decoration: InputDecoration(hintText: tr('Ujumbe (si lazima)'), counterText: '', isDense: true, filled: true, fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _busy || chosen == 0 ? null : _send,
              child: Text(chosen == 0 ? tr('Hamisha') : tr('Hamisha bidhaa :n', {'n': chosen})),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _line(Map<String, dynamic> i) {
    final id = asInt(i['product_id']);
    final units = ((i['units'] as List?) ?? const []).map((u) => ProductUnit.fromJson((u as Map).cast<String, dynamic>())).toList()
      ..sort((a, b) => a.baseQuantity.compareTo(b.baseQuantity));
    final packs = units.where((u) => u.baseQuantity > 1).toList();
    final step = packs.isEmpty ? 1 : packs.first.baseQuantity;
    final max = asInt(i['on_hand']);
    final q = _qty[id] ?? 0;
    final there = i['there'] == null
        ? tr('haina bado')
        : (i['there_out'] == true ? tr('imeisha') : '${i['there_text']}');
    final thereColor = i['there_out'] == true ? dangerRed : (i['there_low'] == true ? warnAmber : kMuted);
    void set(int v) {
      tick();
      setState(() => _qty[id] = v.clamp(0, max));
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: q > 0 ? brandGreen : Colors.transparent, width: 1.4)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${i['name']}', style: const TextStyle(fontWeight: FontWeight.w800, color: kInk)),
            const SizedBox(height: 2),
            Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: kMuted), children: [
              TextSpan(text: '${_name(_to)}: '),
              TextSpan(text: there, style: TextStyle(color: thereColor, fontWeight: FontWeight.w700)),
              TextSpan(text: ' · ${_name(_from)}: ${i['on_hand_text']}'),
            ])),
          ]),
        ),
        Container(
          decoration: BoxDecoration(color: const Color(0xFFEEF4F1), borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.all(3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _stepBtn(Icons.remove_rounded, q > 0 ? () => set(q - step) : null),
            SizedBox(
              width: 66,
              child: Text(q == 0 ? '0' : (units.isEmpty ? '$q' : describeStock(q, units)), textAlign: TextAlign.center, maxLines: 2,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
            ),
            _stepBtn(Icons.add_rounded, q < max ? () => set(q + step) : null),
          ]),
        ),
      ]),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback? f) => SizedBox(
        width: 32,
        height: 32,
        child: IconButton(padding: EdgeInsets.zero, style: IconButton.styleFrom(backgroundColor: Colors.white), onPressed: f, icon: Icon(icon, size: 18)),
      );
}

// ------------------------------------------------------------------ Historia

class _History extends StatelessWidget {
  const _History({required this.api});

  final ApiClient api;

  static const _colors = {'opened': brandGreen, 'closed': Color(0xFFB9C8C2), 'reopened': brandGreen, 'offered': infoBlue, 'accepted': infoBlue, 'declined': warnAmber, 'cancelled': warnAmber};

  @override
  Widget build(BuildContext context) {
    return CachedJson(
      api: api,
      path: 'business/history',
      skeleton: ListView(padding: const EdgeInsets.all(16), children: const [CardSkeleton(height: 300)]),
      builder: (context, d, reload) {
        final items = ((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: T('Kila tawi lilipofunguliwa au kufungwa, na umiliki ulipohamishwa: nani, lini, kwa nini. Haifutiki.', style: TextStyle(fontSize: 12.5, color: kMuted)),
            ),
            InsightCard(
              child: Column(children: [
                if (items.isEmpty) const T('Bado hakuna.', style: TextStyle(color: kMuted)),
                for (var i = 0; i < items.length; i++)
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Column(children: [
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(color: _colors[items[i]['kind']] ?? brandGreen, shape: BoxShape.circle),
                        ),
                        if (i < items.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: const Color(0xFFE1EAE6))),
                      ]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_when(items[i]['at']), style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w700)),
                            Text('${items[i]['title']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kInk)),
                            if (items[i]['detail'] != null || items[i]['by'] != null)
                              Text(
                                [if (items[i]['detail'] != null) '${items[i]['detail']}', if (items[i]['by'] != null) tr('na :a', {'a': items[i]['by']})].join(' · '),
                                style: const TextStyle(fontSize: 12, color: kMuted),
                              ),
                            // v0.65 an accepted hand-over: its certificate
                            if (items[i]['certificate_url'] != null)
                              GestureDetector(
                                onTap: () => launchUrl(Uri.parse('${items[i]['certificate_url']}'), mode: LaunchMode.externalApplication),
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(tr('Fungua hati ya makabidhiano →'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: brandGreen)),
                                ),
                              ),
                          ]),
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  static String _when(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}

// ------------------------------------------------------------------ hand a branch over

/// "Hamisha umiliki": why, to whom, what I stay as, confirmed with my PIN.
/// Nothing changes until the new owner accepts on their own phone.
class HandoverScreen extends StatefulWidget {
  const HandoverScreen({super.key, required this.api, required this.branch});

  final ApiClient api;
  final Map<String, dynamic> branch;

  @override
  State<HandoverScreen> createState() => _HandoverScreenState();
}

class _HandoverScreenState extends State<HandoverScreen> {
  String _reason = 'family';
  String _keep = 'p14';   // v0.65 a hand-over period by default: stay to show them, then leave
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_name.text.trim().isEmpty || _phone.text.trim().length < 9) {
      return setState(() => _error = tr('Andika jina na namba ya simu ya mmiliki mpya.'));
    }
    final pin = await askPin(context, title: tr('Thibitisha kwa PIN yako'));
    if (pin == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post('business/branches/${widget.branch['pharmacy_id']}/offer', {
        'reason': _reason, 'keep_as': _reason == 'co_owner' ? 'co_owner' : (_keep.startsWith('p') ? 'period' : _keep),
        if (_reason != 'co_owner' && _keep.startsWith('p')) 'keep_days': int.parse(_keep.substring(1)),
        'name': _name.text.trim(), 'phone': _phone.text.trim(), 'pin': pin,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Ombi limetumwa. Akikubali, utapata SMS.'))));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _keepRadio(String value, String label) {
    final on = _keep == value;
    return Pressable(
      onTap: () => setState(() => _keep = value),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: on ? primarySoft : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? brandGreen : const Color(0xFFDCE6E1), width: on ? 1.6 : 1),
        ),
        child: Row(children: [
          Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 19, color: on ? brandGreen : kMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w800 : FontWeight.w600))),
        ]),
      ),
    );
  }

  Widget _radio(String value, String label) {
    final on = _reason == value;
    return Pressable(
      onTap: () => setState(() => _reason = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: on ? primarySoft : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? brandGreen : const Color(0xFFDCE6E1), width: on ? 1.6 : 1),
        ),
        child: Row(children: [
          Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 20, color: on ? brandGreen : kMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: TextStyle(fontWeight: on ? FontWeight.w800 : FontWeight.w600))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget h(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 16, 2, 8), child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)));
    final deco = InputDecoration(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE6E1))));
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const T('Hamisha umiliki', style: TextStyle(fontWeight: FontWeight.w800)),
          Text('${widget.branch['name']}', style: const TextStyle(fontSize: 12.5, color: kMuted)),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        h(tr('1. Kwa nini?')),
        _radio('sold', tr('Nimeuza duka')),
        _radio('family', tr('Namkabidhi mwanafamilia')),
        _radio('co_owner', tr('Mmiliki mwenza (tunamiliki wote wawili)')),
        h(tr('2. Mmiliki mpya')),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: deco.copyWith(labelText: tr('Jina lake'))),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: deco.copyWith(labelText: tr('Namba yake ya simu'), hintText: '07…')),
        if (_reason != 'co_owner') ...[
          h(tr('3. Wewe utabaki kama')),
          for (final k in [
            ('p14', tr('Mmiliki mwenza siku 14, kisha natoka')),
            ('p30', tr('Mmiliki mwenza siku 30, kisha natoka')),
            ('staff', tr('Mfanyakazi')),
            ('co_owner', tr('Mmiliki mwenza')),
            ('none', tr('Hapana (natoka sasa)')),
          ])
            _keepRadio(k.$1, k.$2),
        ],
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFF4F8F6), borderRadius: BorderRadius.circular(14)),
          child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12.5, height: 1.5, color: kInk), children: [
            TextSpan(text: '${tr('Kinachohamia:')} ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: tr('leseni, hisa, mauzo, madeni ya wateja, wafanyakazi, malipo ya Saola.')),
            const TextSpan(text: '\n'),
            TextSpan(text: '${tr('Kisichobadilika:')} ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: tr('historia yote inabaki kama ilivyo, na inaonyesha nani alikuwa mmiliki lini.')),
          ])),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: dangerRed))),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _busy ? null : _send,
          child: Text(tr('Tuma ombi kwa mmiliki mpya')),
        ),
        const SizedBox(height: 8),
        const T('Anapata SMS na kukubali kwenye simu yake. Mpaka akubali, hakuna kinachobadilika. Ukiuza duka, Saola wanapewa taarifa ili leseni ihakikiwe.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: kMuted, height: 1.45)),
      ]),
    );
  }
}
