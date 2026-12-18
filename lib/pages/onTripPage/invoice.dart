import '../../functions/meta_ride_events.dart';
import '../../jibli/jibli_handoff.dart';
import 'package:flutter/material.dart';
import 'package:taxista/pages/NavigatorPages/paymentgateways.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../functions/functions.dart';
import '../../growth/gift_widgets.dart';
import '../../styles/styles.dart';
import '../../translations/translation.dart';
import '../../widgets/widgets.dart';
import '../NavigatorPages/walletpage.dart';
import '../loadingPage/loading.dart';
import '../login/login.dart';
import 'booking_confirmation.dart';
import 'invoice_receipt.dart';
import 'map_page.dart';
import 'review_page.dart';
import '../../community/ride_wrap_up.dart';
import '../../navigation/guarded_navigation.dart';
import '../../trips/open_steps.dart' show OpenSteps, OpenRideInvoiceCard;
part 'invoice_sections.dart';

/// The end of a ride: the receipt ([RideReceipt]) and one button to the rating card.
///
/// Owner 2026-12-05: no «اختر طريقة الدفع» here - the rider chose how to pay when he booked, and the server
/// settles a wallet that ran short itself (the rest in cash). Only an unpaid card ride keeps a way out:
/// «ادفع بالبطاقة», and a small «غيّر طريقة الدفع» link to the old choice (cash instead).
class Invoice extends StatefulWidget {
  const Invoice({super.key});

  @override
  // a «جيب لي» order shows its own bill and rating
  // ignore: no_logic_in_create_state
  State<Invoice> createState() {
    final jibli = JibliRide.orderOf(userRequestData);
    return jibli != null ? JibliHandoff<Invoice>(jibli) : _InvoiceState();
  }
}

class _InvoiceState extends State<Invoice> {
  bool _choosePayment = false;
  bool _isLoading = false;
  bool _choosePaymentMethod = false;
  String _error = '';
  String myPaymentMethod = '';

  @override
  void initState() {
    myMarkers.clear();
    promoCode = '';
    payingVia = 0;
    timing = null;
    promoStatus = null;
    super.initState();
    // Meta learns from finished rides, not installs (owner 2026-11-20)
    MetaRideEvents.rideFinished(userRequestData);
  }

  navigateLogout() {
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (context) => const Login()), (route) => false);
  }

  /// the × on top: back to the map, as the old back arrow did
  Future<void> _toMap() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    await refreshUserRequestState();
    if (!mounted) return;
    dropStopList.clear();
    addressList.clear();
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (context) => const Maps()), (route) => false);
  }

  /// an unpaid card ride: the payment gateways (the old «إدفع»)
  Future<void> _payByCard() async {
    setState(() => _isLoading = true);
    final val = await getWalletHistory();
    if (val == 'logout') navigateLogout();
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _choosePayment = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final arabic = languageDirection == 'rtl';
    return Material(
      child: ValueListenableBuilder(
          valueListenable: valueNotifierHome.value,
          builder: (context, value, child) {
            final model = userRequestData.isEmpty
                ? null
                : RideReceiptModel.fromRide(userRequestData, arabic: arabic, stops: tripStops);
            // only a card ride (payment_opt 0) still unpaid needs a step before the rating
            final unpaidCard = model != null && '${userRequestData['payment_opt']}' == '0' && !model.paid;
            return Directionality(
              textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
              child: Stack(
                children: [
                  if (model != null)
                    Positioned.fill(
                      child: RideReceipt(
                        model: model,
                        arabic: arabic,
                        onClose: _toMap,
                        primaryLabel: unpaidCard
                            ? (arabic ? 'ادفع بالبطاقة' : 'Pay by card')
                            : (arabic ? 'قيّم الكابتن' : 'Rate the captain'),
                        // the rating card rises over the invoice
                        onPrimary:
                            unpaidCard ? _payByCard : () => guardedPush(context, RideWrapUp.route(const Review())),
                        linkLabel: unpaidCard ? (arabic ? 'غيّر طريقة الدفع' : 'Change payment method') : null,
                        onLink: unpaidCard
                            ? () => setState(() {
                                  myPaymentMethod = 'card';
                                  _choosePaymentMethod = true;
                                })
                            : null,
                        // «رحلة مفتوحة»: the places one after the other, the km, the minutes and the meter lines
                        openRide:
                            OpenSteps.of(userRequestData) != null ? OpenRideInvoiceCard(ride: userRequestData) : null,
                        // a Taxista gift is part of the discount: named under it
                        discountExtra: userRequestData['id'] == null
                            ? null
                            : RideGiftLine(
                                requestId: userRequestData['id'].toString(),
                                style: GoogleFonts.cairo(fontSize: 12.5, color: const Color(0xff55678A)),
                              ),
                      ),
                    ),
                  _invoiceOverlayA(MediaQuery.of(context).size),
                  _invoiceOverlayB(MediaQuery.of(context).size),
                  if (_isLoading == true) const Positioned(child: Loading()),
                ],
              ),
            );
          }),
    );
  }
}
