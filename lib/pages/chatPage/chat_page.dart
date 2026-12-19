import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../functions/app_sounds.dart';
import '../../functions/calls/admin_call_controller.dart';
import '../../functions/functions.dart';
import '../../styles/styles.dart';
import '../../widgets/call_options.dart';
import '../../widgets/chat/chat_kit.dart';
import '../../widgets/chat/chat_photos.dart';
import '../../widgets/chat/trip_stickers.dart';
import '../../widgets/voice/voice_bubble.dart';
import '../../widgets/voice/voice_send.dart';

/// The chat with the driver during the ride under way. Messages arrive through the ride's live
/// updates (valueNotifierBook); sending also nudges the driver's app through the ride node.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _Outgoing {
  final String text;
  final DateTime at = DateTime.now();
  bool failed = false;

  _Outgoing(this.text);
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final List<_Outgoing> _outgoing = [];
  bool _calling = false;

  bool get _ar => languageDirection == 'rtl';
  String _t(String ar, String en) => _ar ? ar : en;

  Map get _driver {
    final d = userRequestData['driverDetail'];
    return d is Map && d['data'] is Map ? d['data'] as Map : const {};
  }

  /// how many of the driver's messages are here: one more plays the «came in» sound
  int _theirs = -1;

  int _countTheirs() => chatList.whereType<Map>().where((m) => '${m['from_type']}' != '1').length;

  void _heard() {
    final n = _countTheirs();
    if (_theirs >= 0 && n > _theirs) AppSounds.play(AppSounds.received);
    _theirs = n;
  }

  @override
  void initState() {
    super.initState();
    _theirs = _countTheirs();
    valueNotifierBook.value.addListener(_heard);
    getCurrentMessages();
  }

  @override
  void dispose() {
    valueNotifierBook.value.removeListener(_heard);
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// [ready]: a sticker's line (the message box keeps what he was typing)
  Future<void> _sendText([_Outgoing? retry, String? ready]) async {
    final text = retry?.text ?? ready ?? _input.text.trim();
    if (text.isEmpty) return;
    final item = retry ?? _Outgoing(text);
    setState(() {
      item.failed = false;
      if (retry == null) {
        _outgoing.add(item);
        if (ready == null) _input.clear();
      }
    });
    _toBottom();
    final result = await sendMessage(text);
    if (!mounted) return;
    if (result == 'success') AppSounds.play(AppSounds.sent);
    setState(() {
      if (result == 'success') {
        _outgoing.remove(item);
      } else {
        item.failed = true;
      }
    });
  }

  /// 📷: a photo to the driver of this ride (camera or gallery, preview, optional caption)
  Future<void> _sendPhoto() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sent = await ChatPhotos.pickAndSend(context, endpoint: 'send-image', fields: {'request_id': userRequestData['id'].toString()});
    if (sent != null) await voiceMessageSent();
    _toBottom();
  }

  Future<void> _sendVoice() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sent = await VoiceSend.recordAndSend(context, endpoint: 'send-voice', fields: {'request_id': userRequestData['id'].toString()});
    if (sent != null) await voiceMessageSent();
    _toBottom();
  }

  /// "اتصال": the free call through Taxista (no phone numbers), WhatsApp or the phone.
  Future<void> _callDriver() async {
    if (_calling) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await CallOptions.show(
      context,
      peerName: '${_driver['name'] ?? _t('السائق', 'the driver')}',
      mobile: _driver['mobile']?.toString(),
      freeCall: () async {
        setState(() => _calling = true);
        final problem = await AdminCallController.instance.callDriver(requestId: userRequestData['id']?.toString());
        if (mounted) setState(() => _calling = false);
        return problem;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ChatPalette.current();
    final car = [
      [_driver['car_make_name'], _driver['car_model_name']].where((v) => v != null && '$v'.isNotEmpty).join(' '),
      _driver['car_number'],
    ].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    return Directionality(
      textDirection: _ar ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      child: Scaffold(
        backgroundColor: p.background,
        body: Column(children: [
          ChatHeader(
            palette: p,
            title: '${_driver['name'] ?? _t('السائق', 'Driver')}',
            status: car.isNotEmpty ? car : _t('سائق مشوارك', 'Your driver'),
            online: true,
            calling: _calling,
            photo: _driver['profile_picture']?.toString(),
            icon: Icons.local_taxi_rounded,
            onBack: () => Navigator.of(context).maybePop(),
            onCall: _callDriver,
            callLabel: _t('اتصال بالسائق', 'Call the driver'),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              behavior: HitTestBehavior.translucent,
              child: ValueListenableBuilder(
                valueListenable: valueNotifierBook.value,
                builder: (context, _, __) => _body(p),
              ),
            ),
          ),
          // «ستيكرات الرحلة» (owner 2026-12-14): one tap says it
          Container(color: p.background, child: TripStickerPicker(side: 'rider', strip: true, onPick: (line) => _sendText(null, line))),
          ChatComposer(
            palette: p,
            controller: _input,
            focusNode: _inputFocus,
            hint: _t('اكتب رسالة للسائق…', 'Write to the driver…'),
            sendLabel: _t('إرسال', 'Send'),
            voiceLabel: _t('تسجيل رسالة صوتية', 'Record a voice message'),
            onChanged: () => setState(() {}),
            onSend: () => _sendText(),
            onVoice: _sendVoice,
            onPhoto: _sendPhoto,
          ),
        ]),
      ),
    );
  }

  /// a sticker in the conversation: his own on the right as the bubbles are, the time under it
  Widget _stickerRow(ChatPalette p, TripSticker s, int? minutes, bool mine, DateTime? at, {bool seen = false, bool fresh = false, required String id}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(textDirection: ui.TextDirection.ltr, crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            TripStickerArt(key: ValueKey('sticker-msg-$id'), sticker: s, minutes: minutes, pop: fresh),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(at != null ? ChatTime.clock(at, _ar) : '', style: p.text(11, color: p.sub)),
                if (mine) ...[const SizedBox(width: 4), Icon(seen ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: seen ? theme : p.sub)],
              ]),
            ),
          ]),
        ),
      );

  Widget _body(ChatPalette p) {
    final messages = chatList.whereType<Map>().toList();
    if (messages.isEmpty && _outgoing.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(color: theme.withValues(alpha: p.dark ? 0.2 : 0.09), shape: BoxShape.circle),
              child: Icon(Icons.chat_rounded, color: theme, size: 34),
            ),
            const SizedBox(height: 14),
            Text(_t('راسل سائقك', 'Message your driver'), textAlign: TextAlign.center, style: p.text(18, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(_t('اكتب له مكانك بالضبط أو أي ملاحظة عن المشوار، أو اتصل به مجانًا.', 'Tell the driver exactly where you are, or call for free.'),
                textAlign: TextAlign.center, style: p.text(14, color: p.sub, height: 1.6)),
          ]),
        ),
      );
    }
    bool sameRun(Map? a, Map? b) {
      if (a == null || b == null || '${a['from_type']}' != '${b['from_type']}') return false;
      final ta = ChatTime.parse(a['created_at']), tb = ChatTime.parse(b['created_at']);
      return ta != null && tb != null && ChatTime.sameDay(ta, tb) && tb.difference(ta).inMinutes.abs() < 3;
    }

    final rows = <Widget>[];
    DateTime? day;
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      final at = ChatTime.parse(m['created_at']);
      if (at != null && (day == null || !ChatTime.sameDay(day, at))) {
        rows.add(ChatDaySeparator(palette: p, label: ChatTime.dayLabel(at, _ar)));
        day = at;
      }
      final mine = '${m['from_type']}' == '1';
      final sticker = ChatPhotos.of(m).isEmpty && VoiceBubble.fromMessage(m, mine: mine) == null ? TripStickers.read(m['message']) : null;
      if (sticker != null) {
        rows.add(_stickerRow(p, sticker.sticker, sticker.minutes, mine, at, seen: '${m['seen']}' == '1',
            fresh: at != null && DateTime.now().difference(at).inSeconds.abs() < 8, id: '${m['id'] ?? i}'));
        continue;
      }
      rows.add(Padding(
        padding: EdgeInsets.only(top: sameRun(i > 0 ? messages[i - 1] : null, m) ? 2 : 10),
        child: ChatBubble(
          palette: p,
          mine: mine,
          tail: !sameRun(m, i + 1 < messages.length ? messages[i + 1] : null),
          text: ChatPhotos.of(m).isNotEmpty ? ChatPhotos.caption(m) : '${m['message'] ?? ''}',
          photos: ChatPhotos.of(m),
          voice: VoiceBubble.fromMessage(m, mine: mine),
          time: at != null ? ChatTime.clock(at, _ar) : '',
          status: mine ? ('${m['seen']}' == '1' ? ChatDelivery.read : ChatDelivery.sent) : null,
          copiedLabel: _t('تم نسخ الرسالة', 'Message copied'),
        ),
      ));
    }
    for (final o in _outgoing) {
      final sticker = o.failed ? null : TripStickers.read(o.text);
      if (sticker != null) {
        rows.add(_stickerRow(p, sticker.sticker, sticker.minutes, true, o.at, fresh: true, id: 'out-${o.at.microsecondsSinceEpoch}'));
        continue;
      }
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 10),
        child: ChatBubble(
          palette: p,
          mine: true,
          tail: true,
          text: o.text,
          time: ChatTime.clock(o.at, _ar),
          status: o.failed ? ChatDelivery.failed : ChatDelivery.sending,
          failedLabel: _t('لم تُرسل · اضغط لإعادة المحاولة', 'Not sent · tap to retry'),
          onRetry: o.failed ? () => _sendText(o) : null,
          copiedLabel: _t('تم نسخ الرسالة', 'Message copied'),
        ),
      ));
    }
    return SingleChildScrollView(
      controller: _scroll,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );
  }
}
