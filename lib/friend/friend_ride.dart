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
              const Text('الرحلة لشخص ثاني 🧑‍🤝‍🧑', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF0B1B3A))),
              const SizedBox(height: 4),
              const Text('الكابتن يتصل بيه مباشرة، والرحلة تبقى في حسابك.', style: TextStyle(fontSize: 13, color: Color(0xFF5B6782))),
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
                child: Text(name.text.trim().isEmpty ? 'تمام' : 'الرحلة ل${name.text.trim()}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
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

/// the row on the booking screen: «🧑‍🤝‍🧑 الرحلة لشخص ثاني؟» or «الراكب: سالم · 0912…» with ✕
class FriendRideRow extends StatelessWidget {
  const FriendRideRow({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: FriendRide.friend,
        builder: (context, f, _) => Directionality(
          textDirection: TextDirection.rtl,
          child: InkWell(
            key: const ValueKey('friend-row'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => FriendRide.ask(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(children: [
                const Text('🧑‍🤝‍🧑', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(f == null ? 'الرحلة لشخص ثاني؟' : 'الراكب: ${f.name} · ${f.phone}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: f == null ? const Color(0xFF1E88E5) : const Color(0xFF0B1B3A))),
                ),
                if (f != null)
                  IconButton(
                      key: const ValueKey('friend-clear'),
                      visualDensity: VisualDensity.compact,
                      onPressed: FriendRide.clear,
                      icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF5B6782))),
              ]),
            ),
          ),
        ),
      );
}
