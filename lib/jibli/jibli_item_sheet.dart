import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';
import 'package:taxista/widgets/loading.dart';

/// «حاجة مش في القائمة؟ اكتبها وصوّرها»: a name, how many, his own estimate (empty → the city's off-list price),
/// a photo of the kind he wants, and (from a partner store) whether the store itself or any shop near brings it.
class JibliItemSheet extends StatefulWidget {
  const JibliItemSheet({super.key, required this.mode, required this.rules, required this.currency, this.line});

  /// store · near
  final String mode;
  final JibliRules rules;
  final String currency;

  /// the line to change (null: a new one)
  final JibliLine? line;

  /// camera or gallery → the photo's path on the phone (tests give their own)
  static Future<String?> Function(BuildContext context) pick = _pick;

  static Future<JibliLine?> show(BuildContext context, {required String mode, required JibliRules rules, required String currency, JibliLine? line}) =>
      showModalBottomSheet<JibliLine>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => JibliItemSheet(mode: mode, rules: rules, currency: currency, line: line),
      );

  static Future<String?> _pick(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, label, src) in [
              (Icons.photo_camera_outlined, tr('صوّرها توّا', 'Take a photo'), ImageSource.camera),
              (Icons.photo_library_outlined, tr('اختار من الصور', 'Choose from photos'), ImageSource.gallery),
            ])
              ListTile(
                leading: Icon(icon, color: Jb.blue),
                title: Text(label, style: Jb.t(15, w: FontWeight.w800)),
                onTap: () => Navigator.pop(ctx, src),
              ),
          ]),
        ),
      ),
    );
    if (source == null) return null;
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 1400, maxHeight: 1400, imageQuality: 82);
      return f?.path;
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('اسمح للتطبيق بالكاميرا والصور من الإعدادات.', 'Allow the camera and photos in Settings.'))));
      }
      return null;
    }
  }

  @override
  State<JibliItemSheet> createState() => _JibliItemSheetState();
}

class _JibliItemSheetState extends State<JibliItemSheet> {
  late final _name = TextEditingController(text: widget.line?.name ?? '');
  late final _price = TextEditingController(text: widget.line?.estimate == null ? '' : IcStyle.money(widget.line!.estimate!));
  late int _qty = widget.line?.qty ?? 1;
  late String _source = widget.line?.source ?? 'store';
  late String? _photoId = widget.line?.photoId;
  late String? _photoUrl = widget.line?.photoUrl;
  late String? _local = widget.line?.localPath;
  bool _uploading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  num? get _estimate {
    final t = _price.text.trim().replaceAll(',', '.');
    const ar = '٠١٢٣٤٥٦٧٨٩';
    final western = t.split('').map((c) => ar.contains(c) ? '${ar.indexOf(c)}' : c).join();
    final v = num.tryParse(western);
    return v == null || v <= 0 ? null : v;
  }

  Future<void> _photo() async {
    final path = await JibliItemSheet.pick(context);
    if (path == null || !mounted) return;
    setState(() {
      _local = path;
      _uploading = true;
      _error = null;
    });
    final a = await JibliApi.instance.photo(path);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (a.ok) {
        _photoId = jbStr(a.data['photo_id']);
        _photoUrl = jbStr(a.data['url']);
      } else {
        _local = null;
        _error = a.message;
      }
    });
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('اكتب شن تبي.', 'Write what you want.'));
      return;
    }
    if (_uploading) return;
    Navigator.of(context).pop(JibliLine.free(
        name: name, qty: _qty, estimate: _estimate, photoId: _photoId, photoUrl: _photoUrl, localPath: _local, source: widget.mode == 'near' ? 'near' : _source));
  }

  @override
  Widget build(BuildContext context) {
    final off = Jb.money(widget.rules.offListPrice, widget.currency);
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + MediaQuery.of(context).padding.bottom),
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xffD8DEE8), borderRadius: BorderRadius.circular(3)))),
              const SizedBox(height: 12),
              Text(widget.mode == 'near' ? tr('شن تبي الكابتن يجيبلك؟ ✍️', 'What should the captain bring? ✍️') : tr('حاجة مش في القائمة؟ ✍️', 'Something not on the list? ✍️'),
                  style: Jb.t(18, w: FontWeight.w900)),
              Text(tr('اكتبها وصوّرها، والكابتن يدوّر عليها.', 'Write it and add a photo; the captain looks for it.'), style: Jb.t(12.5, c: Jb.sub)),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _photoBox(),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey('jb-item-name'),
                    controller: _name,
                    maxLines: 3,
                    minLines: 3,
                    maxLength: 120,
                    textInputAction: TextInputAction.done,
                    style: Jb.t(14, w: FontWeight.w800),
                    decoration: _input(tr('مثلًا: حفاضات مقاس 4 زي اللي في الصورة', 'e.g. size 4 diapers like the photo')).copyWith(counterText: ''),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('jb-item-price'),
                    controller: _price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: Jb.t(14, w: FontWeight.w800),
                    onChanged: (_) => setState(() {}),
                    decoration: _input(tr('سعرها تقريبًا (اختياري)', 'Rough price (optional)')),
                  ),
                ),
                const SizedBox(width: 10),
                IcStepper(
                  value: '$_qty',
                  label: tr('العدد', 'Qty'),
                  onPlus: _qty >= 99 ? null : () => setState(() => _qty++),
                  onMinus: _qty <= 1 ? null : () => setState(() => _qty--),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                  _estimate == null
                      ? tr('لو ما تعرفش سعرها نحسبوها $off في الحجز، وتدفع اللي دفعه الكابتن بالضبط.', 'If you don\'t know, we hold $off for it; you pay exactly what the captain paid.')
                      : tr('تقريبًا ${Jb.money(_estimate! * _qty, widget.currency)} · تدفع اللي دفعه الكابتن بالضبط.', 'About ${Jb.money(_estimate! * _qty, widget.currency)} · you pay exactly what the captain paid.'),
                  style: Jb.t(11.5, c: Jb.sub)),
              if (widget.mode != 'near') ...[
                const SizedBox(height: 12),
                Text(tr('منين يجيبها؟', 'Where from?'), style: Jb.t(13.5, w: FontWeight.w900)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: IcChip(key: const ValueKey('jb-src-store'), text: tr('من نفس المحل', 'This store'), selected: _source == 'store', fill: true, onTap: () => setState(() => _source = 'store'))),
                  const SizedBox(width: 8),
                  Expanded(child: IcChip(key: const ValueKey('jb-src-near'), text: tr('من أي محل قريب', 'Any shop near'), selected: _source == 'near', fill: true, onTap: () => setState(() => _source = 'near'))),
                ]),
                if (_source == 'near') ...[
                  const SizedBox(height: 6),
                  Text(tr('الكابتن يدفعها من جيبه ويصوّر الإيصال، وترجعله من حجزك بالضبط.', 'The captain pays from his pocket and photographs the receipt; it is paid back from your hold, exactly.'),
                      style: Jb.t(11.5, c: Jb.amber)),
                ],
              ],
              if (_error != null) ...[const SizedBox(height: 8), Text(_error!, style: Jb.t(13, c: Jb.red))],
              const SizedBox(height: 14),
              JbButton(
                key: const ValueKey('jb-item-done'),
                text: widget.line == null ? tr('زيدها للسلة', 'Add to the basket') : tr('حفظ', 'Save'),
                icon: widget.line == null ? Icons.add_rounded : Icons.check_rounded,
                busy: _uploading,
                onTap: _done,
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _photoBox() => InkWell(
        key: const ValueKey('jb-item-photo'),
        onTap: _uploading ? null : _photo,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(color: const Color(0xffF7FAFF), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xffB9CCEB), width: 1.5)),
          child: Stack(fit: StackFit.expand, children: [
            if (_local != null || (_photoUrl ?? '').isNotEmpty)
              JbPhoto(url: _photoUrl ?? '', local: _local, size: 88, radius: 13)
            else
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.add_photo_alternate_rounded, color: Jb.blue, size: 28),
                Text(tr('صوّرها', 'Photo'), style: Jb.t(12, w: FontWeight.w900, c: Jb.blue)),
              ]),
            if (_uploading) Container(color: Colors.white70, alignment: Alignment.center, child: const PulseDot(size: 22, color: LoadingLook.blue)),
          ]),
        ),
      );

  InputDecoration _input(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: Jb.t(13, w: FontWeight.w500, c: Jb.sub),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Jb.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Jb.line, width: 1.5)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Jb.blue, width: 1.5)),
      );
}

/// a line he wrote himself, in the basket: the photo, the name, how many, his estimate, change / remove
class JibliFreeLineTile extends StatelessWidget {
  const JibliFreeLineTile({super.key, required this.line, required this.offList, required this.currency, this.onEdit, this.onRemove, this.storeMode = true});

  final JibliLine line;
  final num offList;
  final String currency;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final bool storeMode;

  @override
  Widget build(BuildContext context) {
    final where = !storeMode ? '' : (line.source == 'near' ? tr(' · من محل قريب', ' · from a shop near') : tr(' · من نفس المحل', ' · from this store'));
    final price = line.estimate == null
        ? tr('بدون سعر: نحجزوا ${Jb.money(offList * line.qty, currency)}', 'No price: we hold ${Jb.money(offList * line.qty, currency)}')
        : tr('قدّرت سعرها: تقريبًا ${Jb.money(line.estimate! * line.qty, currency)}', 'Your estimate: about ${Jb.money(line.estimate! * line.qty, currency)}');
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          JbPhoto(url: line.photoUrl ?? '', local: line.localPath, size: 56, emoji: '✍️', background: const Color(0xffEEF1F6), radius: 12),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${line.name}${line.qty > 1 ? ' ×${line.qty}' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w900)),
              Text('$price$where', maxLines: 2, style: Jb.t(11.5, c: Jb.sub)),
            ]),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: tr('شيلها', 'Remove'),
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded, color: Jb.sub, size: 22),
            ),
        ]),
      ),
    );
  }
}
