import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api_client.dart';
import 'i18n.dart';
import 'net_image.dart';
import 'photo_crop.dart';

/// v0.59.15 A person in a circle: their photo when they've set one, otherwise
/// their initials (as before). Used on the counter phone's sign-in list, the
/// home header, Wafanyakazi and Taarifa zangu.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, this.url, this.size = 44, this.background = const Color(0xFFCDEFE0), this.foreground = const Color(0xFF0E5A44), this.border});

  final String name;
  final String? url;
  final double size;
  final Color background;
  final Color foreground;
  final Border? border;

  static String initialsOf(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return '·';
    return ((parts.first[0]) + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final letters = Center(
      child: Text(initialsOf(name), style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: size * .34)),
    );
    final u = url;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle, border: border),
      child: u == null || u.isEmpty
          ? letters
          : NetImage(u, width: size, height: size, cacheWidth: (size * 3).round(), fallback: letters),
    );
  }
}

/// v0.59.15 Your own photo: take a selfie, choose one, or take it off. Only you
/// set it (the owner can only remove one); it shows in every shop you work in.
/// Returns true when something changed (refresh `me` to see it).
Future<bool> editMyPhoto(BuildContext context, {required ApiClient api, required String name, String? current}) async {
  final has = current != null && current.isNotEmpty;
  Widget action(BuildContext sheet, IconData icon, String label, String value, {bool danger = false}) {
    final fg = danger ? const Color(0xFFC2412D) : const Color(0xFF0E3B31);
    return Material(
      color: danger ? const Color(0xFFFBE9E5) : const Color(0xFFEFF4F2),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(sheet).pop(value),
        child: SizedBox(
          height: 84,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: fg, size: 26),
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg)),
          ]),
        ),
      ),
    );
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: PersonAvatar(name: name, url: current, size: 96)),
          const SizedBox(height: 12),
          Text(tr(has ? 'Picha yako' : 'Weka picha yako'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const T('Si lazima. Inaonekana kwa wenzako dukani na kwenye simu ya kaunta.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: Color(0xFF5B6F69))),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: action(sheet, Icons.photo_camera_front_outlined, tr('Piga picha'), 'camera')),
            const SizedBox(width: 10),
            Expanded(child: action(sheet, Icons.photo_library_outlined, tr('Chagua picha'), 'gallery')),
            if (has) ...[
              const SizedBox(width: 10),
              Expanded(child: action(sheet, Icons.delete_outline_rounded, tr('Ondoa'), 'remove', danger: true)),
            ],
          ]),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;
  try {
    if (choice == 'remove') {
      await api.delete('me/photo');
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Picha imeondolewa.'))));
      return true;
    }
    // A face needs little: the server keeps it at 512 px anyway.
    final file = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (file == null) return false;
    final picked = await file.readAsBytes();
    if (!context.mounted) return false;
    // v0.59.19 see it, move it, zoom it before it's saved
    final cropped = await cropPhoto(context, picked);
    if (cropped == null) return false;
    await api.upload('me/photo', 'photo', cropped, 'picha.png');
    return true;
  } on ApiException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Kamera haikufunguka. Ruhusu Afya Njia kutumia kamera kwenye Settings.'))));
    }
  }
  return false;
}
