import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;

/// «زيد سعرك» on a scheduled ride in the city that no captain took yet (owner 2026-12-11): +2 or +5 (the server
/// says which, and how much is left); the captains who can take it hear the new price.
class ScheduledRaise {
  const ScheduledRaise({required this.steps, required this.left, this.currency = ''});

  final List<double> steps;
  final double left;
  final String currency;

  static ScheduledRaise? from(Map? item) {
    final m = item?['scheduled_raise'];
    if (m is! Map || m['can'] != true) return null;
    final steps = [for (final s in (m['steps'] is List ? m['steps'] as List : const [])) double.tryParse('$s')].whereType<double>().where((s) => s > 0).toList();
    final left = double.tryParse('${m['left'] ?? ''}') ?? 0;
    final usable = steps.where((s) => s <= left).toList();
    if (usable.isEmpty) return null;
    return ScheduledRaise(steps: usable, left: left, currency: '${m['currency'] ?? item?['requested_currency_symbol'] ?? ''}');
  }

  static String money(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  /// tests give their own
  static Future<String?> Function(String rideId, double add) send = _send;

  static Future<String?> _send(String rideId, double add) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/scheduled/$rideId/raise'),
              headers: {'Authorization': 'Bearer ${bearerToken[0].token}', 'Accept': 'application/json', 'Content-Type': 'application/json'},
              body: jsonEncode({'add': add}))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['success'] == true) return null;
      return j is Map && '${j['message'] ?? ''}'.isNotEmpty ? '${j['message']}' : 'ما قدرناش نزيدوا توا.';
    } catch (_) {
      return 'تعذر الاتصال. تأكد من الإنترنت.';
    }
  }
}

/// the row on the ride's card: «ما قبلهاش حد بعد» + «زيد +2» «زيد +5»
class ScheduledRaiseRow extends StatefulWidget {
  const ScheduledRaiseRow({super.key, required this.rideId, required this.raise, required this.onRaised});

  final String rideId;
  final ScheduledRaise raise;
  final Future<void> Function() onRaised;

  @override
  State<ScheduledRaiseRow> createState() => _ScheduledRaiseRowState();
}

class _ScheduledRaiseRowState extends State<ScheduledRaiseRow> {
  bool _busy = false;
  String? _error;

  Future<void> _add(double s) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await ScheduledRaise.send(widget.rideId, s);
    if (!mounted) return;
    if (problem == null) await widget.onRaised();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          key: const ValueKey('scheduled-raise'),
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF5D9A8))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ما قبلهاش حد بعد', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF8A5A00))),
            const Text('زيد شوية على سعرك، والكباتن يشوفوا السعر الجديد.', style: TextStyle(fontSize: 12.5, color: Color(0xFF8A5A00))),
            if (_error != null) Text(_error!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFD7263D), fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(children: [
              for (final s in widget.raise.steps) ...[
                Expanded(
                  child: FilledButton(
                    key: ValueKey('scheduled-raise-${ScheduledRaise.money(s)}'),
                    onPressed: _busy ? null : () => _add(s),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1E88E5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    child: Text('زيد +${ScheduledRaise.money(s)}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
                if (s != widget.raise.steps.last) const SizedBox(width: 8),
              ],
            ]),
          ]),
        ),
      );
}
