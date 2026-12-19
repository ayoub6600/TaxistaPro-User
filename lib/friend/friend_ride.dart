import 'dart:convert';

import 'package:flutter/material.dart';

import '../navigation/guarded_navigation.dart';
import '../pages/NavigatorPages/pickcontacts.dart';

/// «الرحلة لشخص ثاني» (owner 2026-12-11): the rider books a ride now for a friend — his name and phone, typed or
/// picked from the phone's contacts. The server already takes `myself: 0` + `contact_no_other`; the captain sees
/// who rides and calls him directly. One friend for the next booking only: sent once, then forgotten.
class FriendRide {
  static final ValueNotifier<({String name, String phone})?> friend = ValueNotifier(null);

  static void clear() => friend.value = null;

  /// the create-request body with the friend in it (the body as it was without one)
  static String withFriend(dynamic body) {
    final f = friend.value;
    if (f == null || body is! String) return body.toString();
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return body;
      return jsonEncode({...decoded, 'myself': 0, 'contact_no_other': f.phone, 'pickup_poc_name': f.name, 'pickup_poc_mobile': f.phone});
    } catch (_) {
      return body;
    }
  }

  /// a Libyan or Egyptian mobile, spaces and dashes aside
  static bool validPhone(String v) => RegExp(r'^\+?[0-9]{8,15}$').hasMatch(v.replaceAll(RegExp(r'[\s\-()]'), ''));

  static Future<void> ask(BuildContext context) async {
    final name = TextEditingController(text: friend.value?.name ?? '');
    final phone = TextEditingController(text: friend.value?.phone ?? '');
    String? error;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DAE3), borderRadius: BorderRadius.circular(9)))),
              const SizedBox(height: 12),
              const Text('المشوار لشخص ثاني 🧑‍🤝‍🧑', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF0B1B3A))),
              const SizedBox(height: 4),
              const Text('الكابتن يتصل بيه مباشرة، والمشوار يبقى في حسابك.', style: TextStyle(fontSize: 13, color: Color(0xFF5B6782))),
              const SizedBox(height: 12),
              TextField(
                  key: const ValueKey('friend-name'),
                  controller: name,
                  textInputAction: TextInputAction.next,
                  decoration: _box('اسمه')),
              const SizedBox(height: 8),
              TextField(
                  key: const ValueKey('friend-phone'),
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: _box('رقم تليفونه')),
              TextButton.icon(
                key: const ValueKey('friend-contacts'),
                onPressed: () async {
                  final picked = await guardedPush(ctx, MaterialPageRoute(builder: (_) => const PickContact(from: '1')));
                  if (picked == true) {
                    setState(() {
                      name.text = pickedName;
                      phone.text = pickedNumber;
                      error = null;
                    });
                  }
                },
                icon: const Text('📇'),
                label: const Text('اختار من جهات الاتصال', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              if (error != null) Text(error!, style: const TextStyle(color: Color(0xFFD7263D), fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              FilledButton(
                key: const ValueKey('friend-save'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1E88E5), minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () {
                  final n = name.text.trim(), p = phone.text.trim();
                  if (n.isEmpty || !validPhone(p)) {
                    setState(() => error = n.isEmpty ? 'اكتب اسمه.' : 'رقم التليفون مش صحيح.');
                    return;
                  }
                  friend.value = (name: n, phone: p.replaceAll(RegExp(r'[\s\-()]'), ''));
                  Navigator.pop(ctx);
                },
                child: Text(name.text.trim().isEmpty ? 'تمام' : 'المشوار ل${name.text.trim()}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  static InputDecoration _box(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: const Color(0xFFFAFBFD),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFDCE3EE))),
      );
}

/// The card on the booking screen (owner 2026-12-13: «خليها جميلة»): who the ride is for. Empty: a soft invitation;
/// chosen: the friend's letter, name and phone, ✕ gives the ride back to the rider himself.
class FriendRideRow extends StatelessWidget {
  const FriendRideRow({super.key});

  static const _ink = Color(0xFF0B1B3A);
  static const _muted = Color(0xFF6B7A90);
  static const _blue = Color(0xFF0873FF);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: FriendRide.friend,
        builder: (context, f, _) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: f == null ? Colors.white : const Color(0xFFEFF6FF),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: f == null ? const Color(0xFFE3E9F2) : _blue.withValues(alpha: .45), width: f == null ? 1 : 1.3)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('friend-row'),
                onTap: () => FriendRide.ask(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                  child: Row(children: [
                    _face(f?.name),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f == null ? 'المشوار لشخص ثاني؟' : 'الراكب: ${f.name}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w800, color: _ink)),
                        Text(f == null ? 'اطلبها لأهلك أو صاحبك، والكابتن يتصل بيه هو' : '\u2066${f.phone}\u2069 · الكابتن يتصل بيه هو',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, height: 1.45, fontWeight: FontWeight.w600, color: _muted)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    if (f == null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                        decoration: BoxDecoration(color: _blue.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                        child: const Text('اختار', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _blue)),
                      )
                    else
                      IconButton(
                          key: const ValueKey('friend-clear'),
                          tooltip: 'المشوار ليا',
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(backgroundColor: Colors.white),
                          onPressed: FriendRide.clear,
                          icon: const Icon(Icons.close_rounded, size: 18, color: _muted)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _face(String? name) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF3E97FF), _blue])),
        child: name == null
            ? const Icon(Icons.group_add_rounded, size: 21, color: Colors.white)
            : Text(String.fromCharCode(name.runes.first), style: const TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w900, color: Colors.white)),
      );
}
