import 'package:flutter/material.dart';

import '../../../../community/rewards_page.dart';
import '../../../../navigation/guarded_navigation.dart';
import '../../../../widgets/chat/chat_kit.dart' show ChatTime;

const _ink = Color(0xff10264A);
const _sub = Color(0xff687994);
const _blue = Color(0xff0873FF);
const _box = Color(0xffF2F6FC);

/// The campaigns above the home map, compact (owner 2026-12-18): one small circle each with the rides
/// done; a tap opens [CampaignCounterSheet] with the whole story («100 مشوار = 100 دينار», done, left,
/// reward). A welcome gift (no rides to count) is a gift circle.
class HomeCampaignCounters extends StatelessWidget {
  const HomeCampaignCounters({super.key, required this.campaigns, required this.rtl, this.onMore});

  final List<Map<String, dynamic>> campaigns;
  final bool rtl;

  /// «مكافآتي» in the sheet (the rewards page by default)
  final void Function(BuildContext context)? onMore;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in campaigns) _Counter(campaign: HomeCampaign(c, rtl: rtl), onMore: onMore),
        ]),
      );
}

/// What one campaign says, in the words the circle and the sheet use.
class HomeCampaign {
  HomeCampaign(this.raw, {required this.rtl});

  final Map<String, dynamic> raw;
  final bool rtl;

  bool get isSignup => raw['type'] == 'signup_bonus';
  int get done => (raw['completed_rides'] as num?)?.toInt() ?? 0;
  int get target => (raw['required_rides'] as num?)?.toInt() ?? 0;
  int get left => (target - done).clamp(0, target);
  bool get counts => !isSignup && target > 0;
  bool get finished => raw['can_earn_more'] == false;

  String get currency {
    final s = raw['currency_symbol']?.toString();
    if (!rtl) return s == null || s == 'د.ل' ? 'LYD' : s;
    return s == null || s == 'د.ل' || s == 'LYD' ? 'دينار' : s;
  }

  String get reward {
    final n = (raw['reward_amount'] as num?) ?? 0;
    return '${n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toStringAsFixed(2)} $currency';
  }

  /// «100 مشوار = 100 دينار» from the server's numbers; the campaign's own name for the one-ride offers
  String get headline {
    if (isSignup) {
      return raw['signup_bonus_credited'] == true
          ? (rtl ? 'أضفنا $reward لمحفظتك' : '$reward added to your wallet')
          : (rtl ? 'هدية ترحيب $reward' : 'Welcome offer: $reward');
    }
    final name = '${raw['name'] ?? ''}'.trim();
    if (const ['comeback', 'return_trip'].contains(raw['type']) && name.isNotEmpty) return name;
    if (!rtl) return '$target rides = $reward';
    return '$target ${target >= 3 && target <= 10 ? 'مشاوير' : 'مشوار'} = $reward';
  }

  /// a weekly or monthly count says so; a whole-campaign count says its last day (rides campaigns only)
  String? get when {
    if (!counts) return null;
    switch (raw['count_period']) {
      case 'week':
        return rtl ? 'العدّ يرجع من الصفر كل أسبوع' : 'The count restarts every week';
      case 'month':
        return rtl ? 'العدّ يرجع من الصفر كل شهر' : 'The count restarts every month';
    }
    final ends = ChatTime.parse(raw['period_ends_at'] ?? raw['ends_at']);
    if (ends == null) return null;
    final day = ChatTime.dayLabel(ends, rtl);
    return rtl ? 'آخر يوم: $day' : 'Last day: $day';
  }

  String get semantics => counts ? (rtl ? 'كمّلت $done من $target. اضغط للتفاصيل' : '$done of $target rides. Tap for details') : headline;
}

class _Counter extends StatelessWidget {
  const _Counter({required this.campaign, this.onMore});

  final HomeCampaign campaign;
  final void Function(BuildContext context)? onMore;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: campaign.semantics,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => CampaignCounterSheet.open(context, campaign, onMore: onMore),
          child: Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .97),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xffDCEBFF)),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 4))],
            ),
            child: campaign.counts
                ? RideProgressRing(done: campaign.done, target: campaign.target, size: 46)
                : const Icon(Icons.card_giftcard_rounded, color: Color(0xff159668), size: 24),
          ),
        ),
      );
}

/// The tap on a circle: the campaign in full, then «مكافآتي».
class CampaignCounterSheet extends StatelessWidget {
  const CampaignCounterSheet({super.key, required this.campaign, this.onMore});

  final HomeCampaign campaign;
  final void Function(BuildContext context)? onMore;

  static Future<void> open(BuildContext context, HomeCampaign campaign, {void Function(BuildContext context)? onMore}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => CampaignCounterSheet(campaign: campaign, onMore: onMore),
      );

  @override
  Widget build(BuildContext context) {
    final c = campaign;
    final rtl = c.rtl;
    final when = c.when;
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xffDCE3EE), borderRadius: BorderRadius.circular(99)),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: c.counts
                  ? RideProgressRing(done: c.done, target: c.target, size: 84)
                  : const CircleAvatar(
                      radius: 36,
                      backgroundColor: Color(0xffE8F5EE),
                      child: Icon(Icons.card_giftcard_rounded, color: Color(0xff159668), size: 34),
                    ),
            ),
            const SizedBox(height: 12),
            Text(c.headline, textAlign: TextAlign.center, style: const TextStyle(color: _ink, fontSize: 19, fontWeight: FontWeight.w900)),
            if (when != null) ...[
              const SizedBox(height: 4),
              Text(when, textAlign: TextAlign.center, style: const TextStyle(color: _sub, fontSize: 12.5)),
            ],
            const SizedBox(height: 14),
            if (c.counts)
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _stat(rtl ? 'كمّلت' : 'Done', '${c.done}'),
                  const SizedBox(width: 8),
                  _stat(rtl ? 'باقي' : 'Left', '${c.left}'),
                  const SizedBox(width: 8),
                  _stat(rtl ? 'المكافأة' : 'Reward', c.reward, note: c.raw['reward_label']?.toString()),
                ]),
              )
            else
              Text(
                c.raw['signup_bonus_credited'] == true
                    ? (rtl ? 'تنخصم وحدها من أول مشوار' : 'Applied automatically to your first ride')
                    : (rtl ? 'عرض خاص للحسابات الجديدة' : 'A special offer for new accounts'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: _sub, fontSize: 13.5),
              ),
            if (c.counts && c.finished) ...[
              const SizedBox(height: 10),
              Text(rtl ? 'خذيت مكافأة الحملة هذي' : 'You got this campaign\'s reward',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xff159668), fontSize: 13.5, fontWeight: FontWeight.w800)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                style:
                    FilledButton.styleFrom(backgroundColor: _blue, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () {
                  final open = onMore ?? (ctx) => guardedPush(ctx, MaterialPageRoute(builder: (_) => const RewardsPage()));
                  final nav = Navigator.of(context);
                  nav.pop();
                  open(nav.context);
                },
                child: Text(rtl ? 'مكافآتي' : 'My rewards', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _stat(String label, String value, {String? note}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(color: _box, borderRadius: BorderRadius.circular(14)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: const TextStyle(color: _sub, fontSize: 12)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: const TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w900)),
            ),
            if (note != null && note.isNotEmpty)
              Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _sub, fontSize: 10.5)),
          ]),
        ),
      );
}

/// «63» inside a ring that fills toward the campaign's target (the number is the server's count)
class RideProgressRing extends StatelessWidget {
  const RideProgressRing({super.key, required this.done, required this.target, this.size = 46});

  final int done;
  final int target;
  final double size;

  @override
  Widget build(BuildContext context) {
    final value = target <= 0 ? 0.0 : (done / target).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => SizedBox.square(
        dimension: size,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.square(
            dimension: size,
            child: CircularProgressIndicator(
              value: v,
              strokeWidth: size > 60 ? 7 : 4.5,
              strokeCap: StrokeCap.round,
              backgroundColor: const Color(0xffE7EFFA),
              color: _blue,
            ),
          ),
          Text('$done', style: TextStyle(fontWeight: FontWeight.w900, fontSize: size * .32, color: _ink)),
        ]),
      ),
    );
  }
}
