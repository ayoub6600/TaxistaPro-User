import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart';

/// Owner 2026-12-10: the rider's pin was a bit off, the captain reached him and «وصلت» was refused as
/// too far. The server then writes `requests/<id>/arrival_ask` {at, answer:''}; this card asks
/// «الكابتن وصلك؟» and his «إيه» lets the captain's «وصلت» through.
class ArrivalAskCard extends StatefulWidget {
  const ArrivalAskCard({super.key, required this.rideId});
  final String rideId;

  static Widget? of(Map ride) {
    bool yes(Object? v) => v == 1 || v == true || '$v' == '1';
    if (ride['id'] == null || ride['accepted_at'] == null) return null;
    if (yes(ride['is_driver_arrived']) || yes(ride['is_trip_start']) || yes(ride['is_cancelled']) || yes(ride['is_completed'])) {
      return null;
    }
    return ArrivalAskCard(key: ValueKey('arrival-ask-${ride['id']}'), rideId: '${ride['id']}');
  }

  /// the card shows while the ask is fresh (10 minutes) and not answered
  static bool open(Object? node, DateTime now) {
    if (node is! Map) return false;
    final at = int.tryParse('${node['at'] ?? ''}') ?? 0;
    final answered = '${node['answer'] ?? ''}'.isNotEmpty;
    return at > 0 && !answered && now.millisecondsSinceEpoch - at < 10 * 60 * 1000;
  }

  @override
  State<ArrivalAskCard> createState() => _ArrivalAskCardState();
}

class _ArrivalAskCardState extends State<ArrivalAskCard> {
  StreamSubscription<DatabaseEvent>? _sub;
  bool _open = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _sub = FirebaseDatabase.instance.ref('requests/${widget.rideId}/arrival_ask').onValue.listen((e) {
      final open = ArrivalAskCard.open(e.snapshot.value, DateTime.now());
      if (mounted && open != _open) setState(() => _open = open);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _answer(bool yes) async {
    setState(() => _busy = true);
    try {
      await http.post(
        Uri.parse('${url}api/v1/request/confirm-arrival'),
        headers: {'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}', 'Accept': 'application/json'},
        body: {'request_id': widget.rideId, 'yes': yes ? '1' : '0'},
      ).timeout(const Duration(seconds: 12));
    } catch (_) {}
    if (mounted) setState(() { _busy = false; _open = false; });
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) return const SizedBox.shrink();
    final style = GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF102A56));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFE8F1FF), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الكابتن وصلك؟', style: style.copyWith(fontSize: 16, fontWeight: FontWeight.w800)),
          Text('يقول إنه عندك، لكنه بعيد شوية على النقطة اللي طلبت منها.', style: style.copyWith(fontWeight: FontWeight.w500, fontSize: 13)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: FilledButton(
                key: const ValueKey('arrival-ask-yes'),
                onPressed: _busy ? null : () => _answer(true),
                child: Text('إيه، وصلني', style: GoogleFonts.cairo(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => _answer(false),
                child: Text('لا، مازال', style: GoogleFonts.cairo(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
