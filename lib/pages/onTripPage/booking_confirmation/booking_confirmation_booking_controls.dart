part of '../booking_confirmation.dart';

mixin _BookingConfirmationBookingControls
    on
        State<BookingConfirmation>,
        _BookingConfirmationController,
        _BookingConfirmationRequestAction {
  String _selectedPaymentType({required bool rental}) {
    final source = rental ? rentalOption : etaDetails;
    if (choosenVehicle == null ||
        choosenVehicle < 0 ||
        choosenVehicle >= source.length) {
      return '';
    }
    final methods = source[choosenVehicle]['payment_type']
        .toString()
        .split(',')
        .map((method) => method.trim())
        .toList();
    return payingVia >= 0 && payingVia < methods.length
        ? methods[payingVia]
        : '';
  }

  String _selectedPaymentLabel({required bool rental}) {
    final method = _selectedPaymentType(rental: rental);
    final key = switch (method) {
      'cash' => 'text_cash',
      'wallet' => 'text_wallet',
      'wallet_and_cash' => 'text_wallet',
      'card' => 'text_card',
      _ => 'text_upi',
    };
    return languages[choosenLanguage][key];
  }

  /// «أمتعة، حيوانات» from what is chosen; «اختر» when nothing is
  String _preferencesSummary() {
    final rtl = languageDirection == 'rtl';
    final picked = <String>[
      if (addLuggagePreferences == true) rtl ? 'أمتعة' : 'Luggage',
      if (addPetPreferences == true) rtl ? 'حيوان أليف' : 'Pet',
    ];
    return picked.isEmpty ? (rtl ? 'اختر' : 'Choose') : picked.join(rtl ? '، ' : ', ');
  }

  Widget buildBookingControls(Size media, GeoHasher geo) {
    // NOT Theme.of(context).colorScheme here - see bookingBrandColorScheme()
    // doc comment in booking_confirmation.dart for why that silently misses
    // this screen's brand color override in a plain mixin method like this.
    final colors = bookingBrandColorScheme();
    return Container(
      width: media.width,
      padding: EdgeInsets.fromLTRB(
          media.width * 0.05, 14.h, media.width * 0.05, 12.h),
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
              blurRadius: 24,
              color: Colors.black.withValues(alpha: 0.08),
              offset: const Offset(0, -6))
        ],
        color: page,
      ),
      child: Column(
        children: [
          // "سواقيني": a favourite driver free and near for this car type (ride now only). Where
          // «الكابتن المفضل أول» is on, the rider chooses after booking instead (owner 2026-12-04)
          // «الرحلة لشخص ثاني» (owner 2026-12-11): a ride now on a car, for a friend
          // owner 2026-12-15: behind «⋯»; on the page only once a friend is chosen
          if (_friendShown)
            ValueListenableBuilder(
              valueListenable: FriendRide.friend,
              builder: (context, friend, _) => friend == null ? const SizedBox.shrink() : const FriendRideRow(),
            ),
          // the open ride alone runs on the meter: its rates (owner 2026-12-13)
          if (widget.type == 2 && choosenVehicle != null && etaDetails.length > (choosenVehicle as int) && etaDetails[choosenVehicle]['open_meter'] is Map)
            OpenRideMeterNote(terms: etaDetails[choosenVehicle]['open_meter'] as Map),
          if (homeFavorites.value == null &&
              choosenTransportType == 0 &&
              widget.type != 1 &&
              isOutStation != true &&
              choosenVehicle != null &&
              addressList.any((e) => e.type == 'pickup'))
            FavoriteDriverChoice(
              pickLat: addressList.firstWhere((e) => e.type == 'pickup').latlng.latitude,
              pickLng: addressList.firstWhere((e) => e.type == 'pickup').latlng.longitude,
              zoneTypeId: etaDetails[choosenVehicle]['zone_type_id']?.toString(),
            ),
          (choosenTransportType == 1)
              ? Column(
                  children: [
                    InkWell(
                      onTap: () {
                        pickerName.text = addressList[0].name;
                        pickerNumber.text = addressList[0].number;
                        instructions.text =
                            (addressList[0].instructions != null)
                                ? addressList[0].instructions
                                : '';
                        _editUserDetails = true;
                        setState(() {});
                      },
                      child: Column(
                        children: [
                          SizedBox(
                            width: media.width * 0.9,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                SizedBox(
                                  width: media.width * 0.35,
                                  child: Text(
                                    addressList[0].name,
                                    style: GoogleFonts.notoSans(
                                        fontSize: media.width * twelve,
                                        color: buttonColor,
                                        fontWeight: FontWeight.w600),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                SizedBox(
                                  width: media.width * 0.35,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Text(
                                        addressList[0].number,
                                        style: GoogleFonts.notoSans(
                                            fontSize: media.width * twelve,
                                            color: buttonColor,
                                            fontWeight: FontWeight.w600),
                                        textAlign: TextAlign.end,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      SizedBox(
                                        width: media.width * 0.025,
                                      ),
                                      Icon(
                                        Icons.edit,
                                        size: media.width * 0.04,
                                        color: buttonColor,
                                      )
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.0,
                          ),
                          (addressList[0].instructions != null)
                              ? SizedBox(
                                  width: media.width * 0.9,
                                  child: Text(
                                    languages[choosenLanguage]
                                            ['text_instructions'] +
                                        ' : ' +
                                        addressList[0].instructions,
                                    style: GoogleFonts.notoSans(
                                        fontSize: media.width * twelve,
                                        color: verifyDeclined,
                                        fontWeight: FontWeight.w600),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ))
                              : Container()
                        ],
                      ),
                    ),
                  ],
                )
              : Container(),
          (selectedGoodsId != '')
              ? Container(
                  padding: EdgeInsets.only(top: media.width * 0.03),
                  width: media.width * 0.9,
                  child: Column(
                    children: [
                      SizedBox(
                        width: media.width * 0.9,
                        child: Text(
                          languages[choosenLanguage]['text_goods_type'],
                          style: GoogleFonts.notoSans(
                            color: textColor,
                            fontSize: media.width * fourteen,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(height: media.width * 0.02),
                      InkWell(
                        onTap: () async {
                          var val = await guardedPush(
                              context,
                              MaterialPageRoute(
                                  builder: (context) => const ChooseGoods()));
                          if (val) {
                            setState(() {});
                          }
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SizedBox(
                              width: media.width * 0.7,
                              child: Text(
                                goodsTypeList.firstWhere((e) =>
                                            e['id'] ==
                                            int.parse(selectedGoodsId))[
                                        'goods_type_name'] +
                                    ' (' +
                                    goodsSize +
                                    ')',
                                style: GoogleFonts.notoSans(
                                    fontSize: media.width * twelve,
                                    color: buttonColor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios,
                              size: media.width * 0.04,
                              color: buttonColor,
                            )
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : Container(),
          // «عدد الركاب» (owner 2026-12-14): only on a service whose quote offers it (the server decides who sees it)
          if (_passengersShown)
            ValueListenableBuilder<int>(
              valueListenable: PassengerCount.chosen,
              builder: (context, n, _) =>
                  n > 1 ? PassengerCountRow(service: chosenServiceQuote, arabic: languageDirection == 'rtl') : const SizedBox.shrink(),
            ),
          // design v3 (owner 2026-11-29): «الدفع» and «الوقت» side by side in one row, «التفضيلات» and the coupon
          // behind «⋯», smaller tiles, so the services above get the room
          Row(
            children: [
              if (choosenVehicle != null)
                Expanded(child: InkWell(
                  key: const ValueKey('booking-payment'),
                  onTap: _openPayment,
                  borderRadius: BorderRadius.circular(14),
                  child: BookingTile(
                    icon: _selectedPaymentType(rental: widget.type == 1) == 'cash'
                        ? Icons.payments_outlined
                        : Icons.account_balance_wallet_outlined,
                    caption: languageDirection == 'rtl' ? 'الدفع' : 'Payment',
                    value: _selectedPaymentLabel(rental: widget.type == 1),
                    color: colors.primary,
                    compact: true,
                  ),
                )),
              if (_rideLaterShown) ...[
                const SizedBox(width: 8),
                Expanded(child: InkWell(
                  key: const ValueKey('booking-time'),
                  onTap: _openRideLater,
                  borderRadius: BorderRadius.circular(14),
                  child: BookingTile(
                    icon: Icons.schedule_rounded,
                    caption: languageDirection == 'rtl' ? 'الوقت' : 'Time',
                    value: !confirmRideLater
                        ? (languageDirection == 'rtl' ? 'الآن · أو لاحقًا' : 'Now · or later')
                        : scheduleRelativeLabel(choosenDateTime, isRtl: languageDirection == 'rtl'),
                    color: colors.primary,
                    compact: true,
                  ),
                )),
              ],
              if (_preferencesShown || _couponShown || _friendShown || _passengersShown) ...[
                const SizedBox(width: 8),
                _moreButton(colors),
              ],
            ],
          ),
          SizedBox(height: 8.h),
          (selectedGoodsId == '' && choosenTransportType == 1)
              ? Button(
                  width: media.width * 0.9,
                  onTap: () async {
                    var val = await guardedPush(
                        context,
                        MaterialPageRoute(
                            builder: (context) => const ChooseGoods()));
                    if (val) {
                      setState(() {});
                    }
                  },
                  text: languages[choosenLanguage]['text_choose_goods'],
                )
              : SizedBox(
                  width: media.width * 0.9,
                  child: _withChosenGift((gift) => Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // «عليك 4 د.ل من رحلة سابقة…»: said once, calmly, before he books
                      if (bookingPriorBalance(choosenVehicle, gift: gift) case final prior?) ...[
                        SizedBox(width: media.width * 0.9, child: PriorBalanceBookingNote(words: prior)),
                        SizedBox(height: 8.h),
                      ],
                      // «تاكسيستا مفاوضة»: his own «قبول تلقائي لو كابتن قبل سعري» (shown only while the admin allows it)
                      buildRideRequestButton(media, geo, gift: gift),
                    ],
                  )),
                ),
        ],
      ),
    );
  }

  /// «عدد الركاب»: a ride with a destination on a car service; never a rental, a trip between cities, an open
  /// ride or a delivery
  bool get _passengersShown =>
      choosenTransportType == 0 &&
      widget.type == null &&
      isOutStation != true &&
      rentalOption.isEmpty &&
      addressList.any((e) => e.type == 'drop') &&
      PassengerOffer.of(chosenServiceQuote()) != null;

  // ---------------------------------------------------------------- design v3 (owner 2026-11-29)

  Widget _withChosenGift(Widget Function(ServiceGiftQuote? gift) builder) {
    final i = choosenVehicle;
    return i is int && i >= 0 && i < etaDetails.length ? withServiceGift(i, builder) : builder(null);
  }

  /// a negotiated ride asked for now (not booked ahead, not between cities, not a rental or delivery)
  /// «الرحلة لشخص ثاني» (owner 2026-12-11): a ride now on a car, for a friend
  bool get _friendShown => choosenTransportType == 0 && widget.type != 1 && isOutStation != true && choosenVehicle != null;

  bool get _preferencesShown => choosenTransportType == 0 &&
      (userDetails['enable_driver_preference_for_user'] == '1' ||
          userDetails['enable_pet_preference_for_user'] == '1' ||
          userDetails['enable_luggage_preference_for_user'] == '1');

  bool get _rideLaterShown => choosenVehicle != null &&
      !(selectedGoodsId == '' && choosenTransportType == 1) &&
      userDetails['show_ride_later_feature'] == true &&
      (widget.type != null || etaDetails[choosenVehicle]['ride_later_supported'] != false) &&
      isOutStation == false;

  bool get _couponShown => choosenVehicle != null &&
      (widget.type == 1 || etaDetails[choosenVehicle]['coupon_supported'] != false) &&
      widget.type != 2 &&
      isOneWayTrip == true;

  void _openPayment() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => ChoosePaymentMethodContainer(
        type: widget.type,
        onTap: () {
          setState(() => payingVia = choosenInPopUp);
          Navigator.pop(context);
        },
      ),
    );
  }

  void _openPreferences() {
    choosePets = addPetPreferences;
    chooseLuggages = addLuggagePreferences;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => ChoosePreferencesContainer(
        type: widget.type,
        onTap: () {
          setState(() {
            addPetPreferences = choosePets;
            addLuggagePreferences = chooseLuggages;
          });
          Navigator.pop(context);
        },
      ),
    );
  }

  void _openCoupons() {
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (context) => ApplyCouponsContainer(type: widget.type));
  }

  void _openRideLater() {
    final eta = etaDetails[choosenVehicle];
    final service = rentalOption.isEmpty ? eta : rentalOption[choosenVehicle];
    final fare = (rentalOption.isEmpty
            ? quotedFareForPayment(eta, scheduled: choosenTransportType == 0 && widget.type == null, discounted: eta['has_discount'] == true)
            : (double.tryParse((service['has_discount'] == true ? service['discounted_totel'] : service['fare_amount'])?.toString() ?? '') ?? 0))
        .toDouble();
    final walletBalance = rentalOption.isEmpty
        ? (double.tryParse(eta['user_wallet_balance']?.toString() ?? '') ?? 0)
        : (double.tryParse(etaDetails[0]['user_wallet_balance']?.toString() ?? '') ?? 0);
    if ((widget.type == null && choosenTransportType == 0 && rentalOption.isEmpty) || walletCanCoverOrSplit(service, fare: fare, walletBalance: walletBalance)) {
      if (choosenVehicle != null) {
        setState(() {
          choosenDateTime = DateTime.now().add(Duration(minutes: int.parse(userDetails['user_can_make_a_ride_after_x_miniutes'])));
        });
        showModalBottomSheet(context: context, isScrollControlled: true, builder: (context) => RideLaterBottomSheet(type: widget.type));
      }
    } else {
      setState(() => islowwalletbalance = true);
    }
  }

  /// «⋯»: the preferences and the coupon, out of the way until he wants them
  Widget _moreButton(ColorScheme colors) => InkWell(
        key: const ValueKey('booking-more'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => showModalBottomSheet(
          context: context,
          backgroundColor: colors.surface,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          builder: (sheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_friendShown) ...[const FriendRideRow(), const SizedBox(height: 8)],
                if (_passengersShown) ...[PassengerCountRow(service: chosenServiceQuote, arabic: languageDirection == 'rtl'), const SizedBox(height: 8)],
                if (_preferencesShown)
                  ListTile(
                    key: const ValueKey('booking-more-preferences'),
                    leading: Icon(Icons.luggage_outlined, color: colors.primary),
                    title: Text(languageDirection == 'rtl' ? 'التفضيلات' : 'Preferences', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(_preferencesSummary()),
                    onTap: () {
                      Navigator.pop(sheet);
                      _openPreferences();
                    },
                  ),
                if (_couponShown)
                  ListTile(
                    key: const ValueKey('booking-more-coupon'),
                    leading: Icon(Icons.local_offer_outlined, color: colors.primary),
                    title: Text(languages[choosenLanguage]['text_coupons'] ?? 'كوبونات الخصم', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(languageDirection == 'rtl' ? 'أضف كوبون' : 'Add a coupon'),
                    onTap: () {
                      Navigator.pop(sheet);
                      _openCoupons();
                    },
                  ),
              ]),
            ),
          ),
        ),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: .06),
            border: Border.all(color: colors.primary.withValues(alpha: .14)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(Icons.more_horiz_rounded, color: colors.primary, size: 22),
        ),
      );
}
