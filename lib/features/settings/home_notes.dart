import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';
import 'settings_screen.dart';

/// On home (v0.52), above everything else and only when there is something:
///   Kipya        what changed in the last update, once (× = seen)
///   Kuanza       the owner's getting-started steps, until done or closed
/// So a new shop gets going, and an updated one finds the new buttons,
/// without calling anyone.
class HomeNotes extends StatefulWidget {
  const HomeNotes({super.key, required this.session, required this.refreshTick, required this.openScreen});

  final Session session;
  final int refreshTick;
  final OpenScreen openScreen;

  @override
  State<HomeNotes> createState() => _HomeNotesState();
}

class _HomeNotesState extends State<HomeNotes> {
  Map<String, dynamic>? _note;
  Map<String, dynamic>? _checklist;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HomeNotes old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    final api = widget.session.api;
    try {
      final r = await Future.wait([
        api.get('whatsnew'),
        if (widget.session.user?.isOwner == true) api.get('settings'),
      ]);
      if (!mounted) return;
      final unseen = (((r[0] as Map)['unseen'] as List?) ?? const []).cast<Map<String, dynamic>>();
      setState(() {
        _note = unseen.isEmpty ? null : unseen.first;
        _checklist = r.length > 1 ? ((r[1] as Map)['checklist'] as Map?)?.cast<String, dynamic>() : null;
      });
    } on ApiException {
      // Quiet: these are hints, never in the way.
    }
  }

  @override
  Widget build(BuildContext context) {
    final showList = _checklist != null && _checklist!['show'] == true;
    return AnimatedSize(
      duration: Motion.of(context, const Duration(milliseconds: 260)),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_note != null) Appear(child: _whatsNew(_note!)),
        if (showList)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: ChecklistCard(
              checklist: _checklist!,
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => SettingsScreen(session: widget.session, open: 'start', openScreen: widget.openScreen)))
                  .then((_) => _load()),
              onClose: () async {
                setState(() => _checklist = {..._checklist!, 'show': false});
                try {
                  await widget.session.api.patch('settings', {'checklist_dismissed': true});
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Orodha imefichwa. Unaweza kuirudisha kwenye Mipangilio.'))));
                  }
                } on ApiException {
                  _load();
                }
              },
            ),
          ),
      ]),
    );
  }

  Widget _whatsNew(Map<String, dynamic> n) {
    final items = ((n['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    void seen() {
      setState(() => _note = null);
      widget.session.api.post('whatsnew/seen').catchError((_) => null);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Pressable(
        onTap: () {
          seen();
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => WhatsNewScreen(session: widget.session)));
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          decoration: BoxDecoration(color: infoSoft, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            const Icon(Icons.auto_awesome_rounded, color: infoBlue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Kipya: :t', {'t': n['title']}), style: const TextStyle(fontWeight: FontWeight.w800, color: inkColor)),
                if (items.isNotEmpty)
                  Text('${items.first['text']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: mutedText)),
              ]),
            ),
            IconButton(onPressed: seen, tooltip: tr('Funga'), icon: const Icon(Icons.close_rounded, size: 20, color: mutedText)),
          ]),
        ),
      ),
    );
  }
}
