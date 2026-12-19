import 'dart:async';

import 'package:flutter/material.dart';

import '../functions/tr.dart';
import '../functions/voice/voice_api.dart';
import '../jibli/jibli_api.dart';
import '../pages/intercity/intercity_style.dart';
import 'glass.dart';
import 'loading.dart';
import 'voice/voice_recorder_sheet.dart';

/// One reason of the cancel sheet. A ride's reasons come from the server with their price inside the label
/// («غيرت رأيي · 1 د.ل للكابتن», «أجرب التطبيق (ينخصم 2.5 دينار)», «… (مجاني مرة في الشهر)»): the chip shows the
/// reason, and the price as its own small tag. The server alone decides the price; the app only shows it.
class CancelReason {
  const CancelReason({required this.id, required this.text, this.fee = '', this.note = '', this.recoverable = false});

  final String id;
  final String text;

  /// «1 د.ل للكابتن» / «ينخصم 2.5 دينار»; empty = free
  final String fee;

  /// «مجاني مرة في الشهر»
  final String note;

  /// the admin's «treats as no driver found»: the search starts again
  final bool recoverable;

  bool get paid => fee.isNotEmpty;

  /// «1 د.ل» for the button «ألغي · 1 د.ل»
  String get feeShort => fee.replaceAll('للكابتن', '').replaceAll('ينخصم', '').trim();

  static final _toCaptain = RegExp(r'^(.+?)\s*·\s*(\S.*للكابتن)$');
  static final _bracket = RegExp(r'^(.+?)\s*\((.+)\)$');

  /// the label split into (reason, fee, note)
  static (String, String, String) split(String label) {
    final s = label.trim();
    final m = _toCaptain.firstMatch(s);
    if (m != null) return (m.group(1)!.trim(), m.group(2)!.trim(), '');
    final b = _bracket.firstMatch(s);
    if (b != null) {
      final inside = b.group(2)!.trim();
      if (inside.startsWith('ينخصم')) return (b.group(1)!.trim(), inside, '');
      if (inside.startsWith('مجاني')) return (b.group(1)!.trim(), '', inside);
    }
    return (s, '', '');
  }

  /// one row of `common/cancallation/reasons`
  static CancelReason fromServer(Map m) {
    final (text, fee, note) = split('${m['reason'] ?? ''}');
    return CancelReason(id: '${m['id']}', text: text, fee: fee, note: note, recoverable: m['treats_as_no_driver_found'] == true);
  }

  /// what goes to the server: the chosen reason's words, or what he typed under «سبب آخر»
  static String said({required String? selected, required String typed, required List<CancelReason> reasons, String otherId = otherKey}) {
    if (selected == null || selected.isEmpty) return '';
    if (selected == otherId) return typed.trim();
    for (final r in reasons) {
      if (r.id == selected) return r.text;
    }
    return '';
  }

  static const otherKey = 'others';
}

/// What he chose in the sheet.
class CancelChoice {
  const CancelChoice({required this.reasonId, required this.text, this.voice});

  /// the reason's id, [CancelReason.otherKey], or empty (no reason)
  final String reasonId;

  /// the reason's words or what he typed
  final String text;

  /// «قول السبب بصوتك»: the recording, sent to the administration with the order
  final VoiceRecording? voice;
}

enum CancelActionKind { filled, danger, outline }

class CancelAction {
  const CancelAction(this.label, this.onTap, {this.kind = CancelActionKind.filled, this.key, this.icon, this.needsReason = false});

  final String label;
  final FutureOr<void> Function(CancelChoice choice) onTap;
  final CancelActionKind kind;
  final Key? key;
  final IconData? icon;

  /// off until a reason is chosen
  final bool needsReason;
}

/// The glass sheet of a cancel (design board B): «الإلغاء مجاني» big while nobody accepted, the reasons as chips
/// (the price of a paid one on its own tag), «سبب آخر» with a box to write in, the reason by voice, and two
/// buttons. The same body serves «تواصل مع الدعم» after a captain accepted (the problem, then support).
class CancelSheetBody extends StatefulWidget {
  const CancelSheetBody({
    super.key,
    required this.title,
    required this.reasons,
    required this.actions,
    this.free = false,
    this.freeLine,
    this.line,
    this.question,
    this.otherLabel,
    this.otherHint,
    this.selected,
    this.onSelected,
    this.onTyped,
    this.error = '',
    this.notice,
    this.voice = true,
    this.extraFor,
    this.footer,
  });

  final String title;
  final List<CancelReason> reasons;
  final List<CancelAction> actions;

  /// the green «الإلغاء مجاني» on top
  final bool free;
  final String? freeLine;

  /// a short line under the title («الكابتن خالد جاي ليك · 3 دقايق»)
  final String? line;
  final String? question;
  final String? otherLabel;
  final String? otherHint;

  /// the chosen reason when the screen under it keeps it (the ride page); else the sheet keeps its own
  final String? selected;
  final ValueChanged<String>? onSelected;
  final ValueChanged<String>? onTyped;
  final String error;

  /// what the chosen reason means («البحث يرجع من جديد…»), shown under the chips
  final String? Function(CancelReason reason)? notice;

  /// «تقدر تقول السبب بصوتك»
  final bool voice;

  /// a card instead of the buttons for one reason («نبي نزيد حاجات» → «زيد حاجة»)
  final Widget? Function(String reasonId)? extraFor;

  /// a line at the very bottom («الدعم يشوف طلبك على طول…»)
  final Widget? footer;

  @override
  State<CancelSheetBody> createState() => _CancelSheetBodyState();
}

class _CancelSheetBodyState extends State<CancelSheetBody> {
  late String _selected = widget.selected ?? '';
  final _typed = TextEditingController();
  VoiceRecording? _voice;
  int? _busy;

  @override
  void didUpdateWidget(CancelSheetBody old) {
    super.didUpdateWidget(old);
    if (widget.selected != null && widget.selected != _selected) _selected = widget.selected!;
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  CancelReason? get _reason {
    for (final r in widget.reasons) {
      if (r.id == _selected) return r;
    }
    return null;
  }

  CancelChoice get _choice => CancelChoice(
        reasonId: _selected,
        text: CancelReason.said(selected: _selected, typed: _typed.text, reasons: widget.reasons),
        voice: _voice,
      );

  void _pick(String id) {
    setState(() => _selected = _selected == id ? '' : id);
    widget.onSelected?.call(_selected);
  }

  Future<void> _record() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final rec = await VoiceRecorderSheet.show(context, maxSeconds: 60);
    if (rec != null && mounted) setState(() => _voice = rec);
  }

  Future<void> _run(int i, CancelAction a) async {
    if (_busy != null) return;
    setState(() => _busy = i);
    try {
      await a.onTap(_choice);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _reason;
    final extra = widget.extraFor?.call(_selected);
    final notice = r == null ? null : widget.notice?.call(r);
    final anyPaid = widget.reasons.any((x) => x.paid);
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, key: const ValueKey('cancel-title'), style: IcStyle.t(20, w: FontWeight.w900, c: _ink)),
          if (widget.free) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('cancel-free'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: _greenBg, borderRadius: BorderRadius.circular(16)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.verified_rounded, color: _green, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('الإلغاء مجاني', 'Cancelling is free'), style: IcStyle.t(16, w: FontWeight.w900, c: _green)),
                    if ((widget.freeLine ?? '').isNotEmpty) Text(widget.freeLine!, style: IcStyle.t(12.5, w: FontWeight.w700, c: _green)),
                  ]),
                ),
              ]),
            ),
          ] else if ((widget.line ?? '').isNotEmpty || anyPaid) ...[
            const SizedBox(height: 4),
            if (anyPaid) Text(tr('فيه أسباب عليها رسوم صغيرة للكابتن', 'Some reasons carry a small fee for the captain'), style: IcStyle.t(13, w: FontWeight.w700, c: _sub)),
            if ((widget.line ?? '').isNotEmpty) Text(widget.line!, style: IcStyle.t(13, w: FontWeight.w700, c: _sub)),
          ],
          const SizedBox(height: 14),
          Text(widget.question ?? tr('علاش؟ (اختياري)', 'Why? (optional)'), style: IcStyle.t(14, w: FontWeight.w900, c: _ink)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in widget.reasons) _chip(x.id, x.text, tag: x.paid ? x.feeShort : (x.note.isNotEmpty ? x.note : null), paid: x.paid),
            _chip(CancelReason.otherKey, widget.otherLabel ?? tr('سبب آخر', 'Another reason')),
          ]),
          if (_selected == CancelReason.otherKey) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('cancel-other'),
              controller: _typed,
              minLines: 1,
              maxLines: 3,
              autofocus: true,
              onChanged: widget.onTyped,
              style: IcStyle.t(14, c: _ink),
              decoration: InputDecoration(
                hintText: widget.otherHint ?? tr('اكتب السبب…', 'Write the reason…'),
                hintStyle: IcStyle.t(14, c: _grey),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _line)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _blue, width: 1.5)),
              ),
            ),
          ],
          if (widget.voice) ...[const SizedBox(height: 10), _voiceRow()],
          if (r != null && r.paid) ...[
            const SizedBox(height: 10),
            _note(tr('بالسبب هذا تدفع ${r.feeShort} للكابتن على وقته ومشواره.', 'With this reason you pay ${r.feeShort} to the captain for his time and drive.'),
                warn: true, key: const ValueKey('cancel-fee-note')),
          ],
          if (notice != null && notice.isNotEmpty) ...[const SizedBox(height: 10), _note(notice)],
          if (widget.error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(widget.error, style: IcStyle.t(12.5, w: FontWeight.w700, c: _red)),
          ],
          const SizedBox(height: 16),
          if (extra != null)
            extra
          else
            for (var i = 0; i < widget.actions.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _button(i, widget.actions[i], r),
            ],
          if (widget.footer != null) ...[const SizedBox(height: 10), widget.footer!],
        ]),
      ),
    );
  }

  Widget _chip(String id, String text, {String? tag, bool paid = false}) {
    final on = _selected == id;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? _blue : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: on ? _blue : _line, width: 1.3)),
        child: InkWell(
          key: ValueKey('cancel-reason-$id'),
          customBorder: const StadiumBorder(),
          onTap: () => _pick(id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(text, style: IcStyle.t(13.5, w: FontWeight.w800, c: on ? Colors.white : _ink))),
              if (tag != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: on ? Colors.white.withValues(alpha: .22) : (paid ? _amberBg : _greenBg),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(tag, style: IcStyle.t(11.5, w: FontWeight.w900, c: on ? Colors.white : (paid ? _amber : _green))),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _voiceRow() {
    final v = _voice;
    if (v == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('cancel-voice'),
          onPressed: _record,
          style: TextButton.styleFrom(foregroundColor: _blue, padding: const EdgeInsets.symmetric(horizontal: 6)),
          icon: const Icon(Icons.mic_rounded, size: 20),
          label: Text(tr('تقدر تقول السبب بصوتك', 'You can say the reason with your voice'), style: IcStyle.t(13, w: FontWeight.w800, c: _blue)),
        ),
      );
    }
    final s = (v.durationMs / 1000).round();
    return Container(
      key: const ValueKey('cancel-voice-ready'),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(color: _blueBg, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.graphic_eq_rounded, color: _blue, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(tr('سجّلت السبب · ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', 'Reason recorded · ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'), style: IcStyle.t(13, w: FontWeight.w800, c: _ink))),
        IconButton(
          tooltip: tr('امسح', 'Delete'),
          onPressed: () => setState(() => _voice = null),
          icon: const Icon(Icons.close_rounded, color: _sub, size: 20),
        ),
      ]),
    );
  }

  Widget _note(String text, {bool warn = false, Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: warn ? _amberBg : _blueBg, borderRadius: BorderRadius.circular(14)),
        child: Text(text, style: IcStyle.t(12.5, w: FontWeight.w800, c: warn ? _amber : const Color(0xff102A56))),
      );

  Widget _button(int i, CancelAction a, CancelReason? r) {
    final busy = _busy == i;
    final off = (a.needsReason && _selected.isEmpty) || (_busy != null && !busy);
    final (bg, fg, border) = switch (a.kind) {
      CancelActionKind.filled => (_blue, Colors.white, _blue),
      CancelActionKind.danger => (Colors.white, _red, const Color(0xffF3C4BE)),
      CancelActionKind.outline => (Colors.white, _blue, const Color(0xffBBD5FF)),
    };
    return Opacity(
      opacity: off ? .5 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border, width: 1.4)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: a.key,
          onTap: off || busy ? null : () => _run(i, a),
          child: SizedBox(
            height: 52,
            child: BusyLine(
              busy: busy,
              color: fg,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (a.icon != null) ...[Icon(a.icon, color: fg, size: 20), const SizedBox(width: 8)],
                Flexible(child: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: IcStyle.t(15.5, w: FontWeight.w900, c: fg))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cancel sheet as a modal glass sheet (the «جيب لي» order; the ride page shows the same body over itself).
class CancelSheet {
  CancelSheet._();

  static Future<T?> show<T>(BuildContext context, Widget Function(BuildContext sheet) body) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: const Color(0x590D1A3D),
        builder: (c) => GlassSheetFrame(child: body(c)),
      );
}

/// «تقدر تقول السبب بصوتك»: the recording goes to the administration's chat with the order (or the ride)
/// attached, like any voice message of the support chat. Quietly: a failure never stands in his way.
class CancelVoice {
  CancelVoice._();

  /// tests replace the upload
  static Future<void> Function(String type, String id, VoiceRecording rec) send = _send;

  static Future<void> _send(String type, String id, VoiceRecording rec) async {
    var chat = '';
    try {
      final a = await JibliApi.instance.support(type, id).timeout(const Duration(seconds: 8));
      if (a.ok) chat = '${a.data['chat_id'] ?? ''}';
    } catch (_) {}
    await upload(chat, rec);
  }

  /// the recording into the support chat [chat] (empty: his chat with the administration, as the chat page does)
  static Future<void> Function(String chat, VoiceRecording rec) upload = _upload;

  static Future<void> _upload(String chat, VoiceRecording rec) async {
    try {
      final key = VoiceApi.newClientId();
      for (var i = 0; i < 2; i++) {
        final r = await VoiceApi.upload(
            endpoint: 'send-voice-message', file: rec.file, durationMs: rec.durationMs, clientId: key, fields: {if (chat.isNotEmpty) 'chat_id': chat});
        if (r.ok || !r.retryable) break;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      await rec.file.delete();
    } catch (_) {}
  }
}

const _ink = Color(0xff0F1B33);
const _sub = Color(0xff5B6884);
const _grey = Color(0xff98A2B3);
const _line = Color(0xffE3E8F2);
const _blue = Color(0xff0873FF);
const _blueBg = Color(0xffEEF4FF);
const _green = Color(0xff0F7A4A);
const _greenBg = Color(0xffE2F5EA);
const _amber = Color(0xff8A5A00);
const _amberBg = Color(0xffFFF2D6);
const _red = Color(0xffB42318);
