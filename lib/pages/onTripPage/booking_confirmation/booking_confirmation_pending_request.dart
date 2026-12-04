part of '../booking_confirmation.dart';

mixin _BookingConfirmationPendingRequest
    on
        State<BookingConfirmation>,
        _BookingConfirmationController,
        _BookingConfirmationWaitingTurns {
  Widget buildPendingRequestOverlay(Size media) {
    if (userRequestData['silent_search'] == true || userRequestData['next_driver'] is Map) {
      return Positioned(
        bottom: 0,
        child: _SearchStatusCard(
          width: media.width,
          next: userRequestData['next_driver'] is Map ? userRequestData['next_driver'] as Map : null,
          onCancel: _confirmAndCancelSearchingRequest,
        ),
      );
    }
    return (userRequestData.isNotEmpty &&
            userRequestData['accepted_at'] == null &&
            (userRequestData['is_later'] == null ||
                userRequestData['is_later'] == 0))
        ? isLegacyBiddingSearchRequest(userRequestData, userDetails)
            ? Positioned(
                bottom: 0,
                child: StreamBuilder<Object>(
                    stream: LiveQueries.watchQuery(
                      'bid-meta:${userRequestData["id"]}',
                      () => FirebaseDatabase.instance
                          .ref()
                          .child('bid-meta/${userRequestData["id"]}'),
                    ),
                    builder: (context, AsyncSnapshot event) {
                      List driverList = [];
                      Map rideList = {};
                      if (event.data != null) {
                        DataSnapshot snapshots = event.data!.snapshot;
                        if (snapshots.value != null) {
                          rideList = jsonDecode(jsonEncode(snapshots.value));
                          if (updateAmount.text.isEmpty) {
                            updateAmount.text = rideList['price'].toString();
                          }
                          if (rideList['drivers'] != null) {
                            Map driver = rideList['drivers'];
                            driver.forEach((key, value) {
                              if (driver[key]['is_rejected'] == 'none') {
                                driverList.add(value);

                                if (driverList.isNotEmpty) {
                                  audioPlayers.play(AssetSource(audio));
                                }
                              }
                            });

                            if (driverList.isNotEmpty) {
                              if (driverBck.isNotEmpty &&
                                  driverList[0]['user_id'] !=
                                      driverBck[0]['user_id']) {
                                driverBck = driverList;
                              } else if (driverBck.isEmpty) {
                                driverBck = driverList;
                              }
                            } else {
                              driverBck = driverList;
                            }
                          } else {
                            driverBck = driverList;
                          }
                        }
                      }
                      if (rideList == {}) {
                        userRequestData = {};
                        setState(() {});
                      }

                      return Container(
                        width: media.width * 1,
                        height: media.height * 1,
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: media.width * 1,
                          height: (driverList.isNotEmpty)
                              ? media.height * 1
                              : media.width * 0.72,
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(12),
                                topRight: Radius.circular(12)),
                            color: page,
                          ),
                          padding: (driverList.isNotEmpty)
                              ? EdgeInsets.fromLTRB(
                                  0,
                                  media.width * 0.1 +
                                      MediaQuery.of(context).padding.top,
                                  0,
                                  0)
                              : EdgeInsets.fromLTRB(
                                  0, media.width * 0.05, 0, media.width * 0.05),
                          child: Column(
                            children: [
                              Container(
                                width: media.width * 0.9,
                                alignment: Alignment.centerRight,
                                child: InkWell(
                                  onTap: () async {
                                    // Pre-accept cancel must show the same
                                    // admin-configured reason picker as the
                                    // post-accept flow - never an immediate,
                                    // reason-less cancel (see
                                    // fetchPreAcceptCancelReasons()).
                                    await fetchPreAcceptCancelReasons();
                                    if (!mounted) return;
                                    setState(() {
                                      _cancelReason = '';
                                      _cancelCustomReason = '';
                                      _cancellingError = '';
                                      _cancelling = true;
                                    });
                                  },
                                  child: Text(
                                    languages[choosenLanguage]['text_cancel'],
                                    style: GoogleFonts.notoSans(
                                        fontSize: media.width * sixteen,
                                        color: Colors.red),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: media.width * 0.02,
                              ),
                              Text(
                                languages[choosenLanguage]
                                    ['text_findingdriver'],
                                style: GoogleFonts.notoSans(
                                    fontSize: media.width * sixteen,
                                    color: textColor,
                                    fontWeight: FontWeight.w600),
                              ),
                              (driverList.isNotEmpty)
                                  ? Expanded(
                                      child: Container(
                                        width: media.width * 1,
                                        padding: EdgeInsets.fromLTRB(
                                            media.width * 0.05,
                                            media.width * 0.05 +
                                                MediaQuery.of(context)
                                                    .padding
                                                    .top,
                                            media.width * 0.05,
                                            media.width * 0.05),
                                        child: SingleChildScrollView(
                                          child: Column(
                                              children: driverList
                                                  .asMap()
                                                  .map((key, value) {
                                                    return MapEntry(
                                                        key,
                                                        ValueListenableBuilder(
                                                            valueListenable:
                                                                valueNotifierTimer
                                                                    .value,
                                                            builder: (context,
                                                                value, child) {
                                                              var val = DateTime
                                                                      .now()
                                                                  .difference(DateTime.fromMillisecondsSinceEpoch(
                                                                      driverList[
                                                                              key]
                                                                          [
                                                                          'bid_time']))
                                                                  .inSeconds;
                                                              var calcDistance = calculateDistance(
                                                                  userRequestData[
                                                                      'pick_lat'],
                                                                  userRequestData[
                                                                      'pick_lng'],
                                                                  double.parse(driverList[
                                                                              key]
                                                                          [
                                                                          'lat']
                                                                      .toString()),
                                                                  double.parse(
                                                                      driverList[key]
                                                                              [
                                                                              'lng']
                                                                          .toString()));
                                                              if (int.parse(val
                                                                      .toString()) >=
                                                                  int.parse(userDetails[
                                                                              'maximum_time_for_find_drivers_for_bitting_ride']
                                                                          .toString()) +
                                                                      5) {
                                                                FirebaseDatabase
                                                                    .instance
                                                                    .ref()
                                                                    .child(
                                                                        'bid-meta/${userRequestData["id"]}/drivers/driver_${driverList[key]["driver_id"]}')
                                                                    .update({
                                                                  "is_rejected":
                                                                      'by_user'
                                                                });
                                                              }
                                                              return Container(
                                                                margin: EdgeInsets.only(
                                                                    bottom: media
                                                                            .width *
                                                                        0.025),
                                                                decoration:
                                                                    BoxDecoration(
                                                                        color:
                                                                            page,
                                                                        boxShadow: [
                                                                      BoxShadow(
                                                                          blurRadius:
                                                                              2,
                                                                          spreadRadius:
                                                                              2,
                                                                          color: Colors
                                                                              .black
                                                                              .withOpacity(0.2))
                                                                    ]),
                                                                child: Column(
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment
                                                                          .start,
                                                                  children: [
                                                                    Container(
                                                                      height: 5,
                                                                      width: (val <
                                                                              int.parse(userDetails['maximum_time_for_find_drivers_for_bitting_ride']
                                                                                  .toString()))
                                                                          ? (media.width * 0.85 / int.parse(userDetails['maximum_time_for_find_drivers_for_bitting_ride'].toString())) *
                                                                              (int.parse(userDetails['maximum_time_for_find_drivers_for_bitting_ride'].toString()) - double.parse(val.toString()))
                                                                          : 0,
                                                                      color:
                                                                          buttonColor,
                                                                    ),
                                                                    Container(
                                                                      padding: EdgeInsets.all(
                                                                          media.width *
                                                                              0.05),
                                                                      child:
                                                                          Column(
                                                                        children: [
                                                                          Row(
                                                                            mainAxisAlignment:
                                                                                MainAxisAlignment.start,
                                                                            children: [
                                                                              Container(
                                                                                width: media.width * 0.1,
                                                                                height: media.width * 0.1,
                                                                                decoration: BoxDecoration(shape: BoxShape.circle, image: DecorationImage(image: NetworkImage(driverList[key]['driver_img']), fit: BoxFit.cover)),
                                                                              ),
                                                                              SizedBox(
                                                                                width: media.width * 0.05,
                                                                              ),
                                                                              Expanded(
                                                                                child: Column(
                                                                                  mainAxisAlignment: MainAxisAlignment.start,
                                                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                                                  children: [
                                                                                    Text(
                                                                                      driverList[key]['driver_name'],
                                                                                      style: GoogleFonts.notoSans(fontSize: media.width * fourteen, color: textColor, fontWeight: FontWeight.w600),
                                                                                      textAlign: TextAlign.left,
                                                                                      maxLines: 1,
                                                                                    ),
                                                                                    SizedBox(
                                                                                      height: media.width * 0.025,
                                                                                    ),
                                                                                    Text(
                                                                                      '${driverList[key]['vehicle_make']} ${driverList[key]['vehicle_model']}',
                                                                                      style: GoogleFonts.notoSans(fontSize: media.width * fourteen, color: textColor, fontWeight: FontWeight.w600),
                                                                                      textAlign: TextAlign.left,
                                                                                      maxLines: 1,
                                                                                    ),
                                                                                  ],
                                                                                ),
                                                                              ),
                                                                              SizedBox(
                                                                                width: media.width * 0.01,
                                                                              ),
                                                                              Expanded(
                                                                                child: Column(
                                                                                  mainAxisAlignment: MainAxisAlignment.start,
                                                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                                                  children: [
                                                                                    Text(
                                                                                      moneyText(driverList[key]['price'], rideList['currency'], arabic: languageDirection == 'rtl'),
                                                                                      style: GoogleFonts.notoSans(fontSize: media.width * twelve, color: textColor, fontWeight: FontWeight.w600),
                                                                                      textAlign: TextAlign.center,
                                                                                      maxLines: 1,
                                                                                    ),
                                                                                    SizedBox(
                                                                                      height: media.width * 0.025,
                                                                                    ),
                                                                                    Text(
                                                                                      (calcDistance != null) ? '${double.parse((calcDistance / 1000).toString()).toStringAsFixed(0)} km' : '',
                                                                                      style: GoogleFonts.notoSans(fontSize: media.width * fourteen, color: textColor, fontWeight: FontWeight.w600),
                                                                                      textAlign: TextAlign.center,
                                                                                      maxLines: 1,
                                                                                    ),
                                                                                  ],
                                                                                ),
                                                                              )
                                                                            ],
                                                                          ),
                                                                          SizedBox(
                                                                            height:
                                                                                media.width * 0.05,
                                                                          ),
                                                                          Row(
                                                                            mainAxisAlignment:
                                                                                MainAxisAlignment.spaceBetween,
                                                                            children: [
                                                                              Button(
                                                                                onTap: () async {
                                                                                  setState(() {
                                                                                    isLoading = true;
                                                                                  });
                                                                                  var val = await acceptRequest(jsonEncode({
                                                                                    'driver_id': driverList[key]['driver_id'],
                                                                                    'request_id': userRequestData['id'],
                                                                                    'accepted_ride_fare': driverList[key]['price'].toString(),
                                                                                    'offerred_ride_fare': rideList['price'],
                                                                                  }));
                                                                                  if (val == 'success') {
                                                                                    await FirebaseDatabase.instance.ref().child('bid-meta/${userRequestData["id"]}').remove();
                                                                                  }
                                                                                  setState(() {
                                                                                    isLoading = false;
                                                                                  });
                                                                                },
                                                                                text: languages[choosenLanguage]['text_accept'],
                                                                                width: media.width * 0.35,
                                                                                color: online,
                                                                                borcolor: online,
                                                                                textcolor: page,
                                                                              ),
                                                                              Button(
                                                                                onTap: () async {
                                                                                  setState(() {
                                                                                    isLoading = true;
                                                                                  });
                                                                                  await FirebaseDatabase.instance.ref().child('bid-meta/${userRequestData["id"]}/drivers/driver_${driverList[key]["driver_id"]}').update({
                                                                                    "is_rejected": 'by_user'
                                                                                  });
                                                                                  setState(() {
                                                                                    isLoading = false;
                                                                                  });
                                                                                },
                                                                                text: languages[choosenLanguage]['text_decline'],
                                                                                width: media.width * 0.35,
                                                                                color: verifyDeclined,
                                                                                borcolor: verifyDeclined,
                                                                                textcolor: page,
                                                                              )
                                                                            ],
                                                                          )
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              );
                                                            }));
                                                  })
                                                  .values
                                                  .toList()),
                                        ),
                                      ),
                                    )
                                  : Container(),
                              if (driverList.isEmpty)
                                Column(
                                  children: [
                                    SizedBox(
                                      height: media.width * 0.01,
                                    ),
                                    SizedBox(
                                      width: media.width * 0.9,
                                      child: Text(
                                        '${languages[choosenLanguage]['text_offered_fare']} : ${moneyText(rideList['price'], rideList['currency'], arabic: languageDirection == 'rtl')}',
                                        style: GoogleFonts.notoSans(
                                            fontSize: media.width * sixteen,
                                            color: textColor,
                                            fontWeight: FontWeight.w600),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    SizedBox(
                                      height: media.width * 0.01,
                                    ),
                                    SizedBox(
                                      width: media.width * 0.9,
                                      child: Text(
                                        languages[choosenLanguage]
                                            ['text_current_fare'],
                                        style: GoogleFonts.notoSans(
                                            fontSize: media.width * eighteen,
                                            color: textColor,
                                            fontWeight: FontWeight.w600),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    Container(
                                      width: media.width * 0.9,
                                      padding: EdgeInsets.only(
                                          top: media.width * 0.02),
                                      child: (updateAmount.text.isNotEmpty &&
                                              updateAmount.text != 'null')
                                          ? Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceEvenly,
                                              children: [
                                                InkWell(
                                                  onTap: () {
                                                    if (updateAmount
                                                            .text.isNotEmpty &&
                                                        (userRequestData['bidding_low_percentage'] ==
                                                                0 ||
                                                            (double.parse(updateAmount
                                                                        .text
                                                                        .toString()) -
                                                                    ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.'))
                                                                        ? double.parse(userDetails['bidding_amount_increase_or_decrease']
                                                                            .toString())
                                                                        : int.parse(userDetails['bidding_amount_increase_or_decrease']
                                                                            .toString()))) >=
                                                                (double.parse(userRequestData['request_eta_amount'].toString()) -
                                                                    ((double.parse(userRequestData['bidding_low_percentage'].toString()) /
                                                                            100) *
                                                                        double.parse(userRequestData['request_eta_amount'].toString()))))) {
                                                      setState(() {
                                                        updateAmount.text = (updateAmount
                                                                .text.isEmpty)
                                                            ? (rideList['price']
                                                                    .toString()
                                                                    .contains(
                                                                        '.'))
                                                                ? (double.parse(rideList['price'].toString()) - ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toStringAsFixed(
                                                                        2)
                                                                : (int.parse(rideList['price'].toString()) - ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toString()
                                                            : (updateAmount.text
                                                                    .toString()
                                                                    .contains(
                                                                        '.'))
                                                                ? (double.parse(updateAmount.text.toString()) - ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toStringAsFixed(
                                                                        2)
                                                                : (int.parse(updateAmount.text.toString()) -
                                                                        ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.'))
                                                                            ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString())
                                                                            : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toString();
                                                      });
                                                    }
                                                  },
                                                  child: Container(
                                                    width: media.width * 0.2,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                        color: (updateAmount
                                                                    .text
                                                                    .isNotEmpty &&
                                                                (userRequestData['bidding_low_percentage'] ==
                                                                        0 ||
                                                                    (double.parse(updateAmount.text.toString()) - ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString()))) >=
                                                                        (double.parse(userRequestData['request_eta_amount'].toString()) -
                                                                            ((double.parse(userRequestData['bidding_low_percentage'].toString()) / 100) *
                                                                                double.parse(userRequestData['request_eta_amount']
                                                                                    .toString())))))
                                                            ? (isDarkTheme)
                                                                ? Colors.white
                                                                : Colors.black
                                                            : borderLines,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                media.width *
                                                                    0.04)),
                                                    padding: EdgeInsets.all(
                                                        media.width * 0.025),
                                                    child: Text(
                                                      (userDetails[
                                                                  'bidding_amount_increase_or_decrease']
                                                              .toString()
                                                              .contains('.'))
                                                          ? '-${double.parse(userDetails['bidding_amount_increase_or_decrease'].toString())}'
                                                          : '-${int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())}',
                                                      style: GoogleFonts.notoSans(
                                                          fontSize:
                                                              media.width *
                                                                  fourteen,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: (isDarkTheme)
                                                              ? Colors.black
                                                              : Colors.white),
                                                    ),
                                                  ),
                                                ),
                                                SizedBox(
                                                  width: media.width * 0.4,
                                                  child: TextField(
                                                    enabled: false,
                                                    textAlign: TextAlign.center,
                                                    keyboardType:
                                                        TextInputType.number,
                                                    controller: updateAmount,
                                                    decoration: InputDecoration(
                                                      hintText: (rideList
                                                              .isNotEmpty)
                                                          ? rideList['price']
                                                              .toString()
                                                          : '',
                                                      hintStyle:
                                                          GoogleFonts.notoSans(
                                                              fontSize:
                                                                  media.width *
                                                                      sixteen,
                                                              color: textColor),
                                                      border: UnderlineInputBorder(
                                                          borderSide: BorderSide(
                                                              color:
                                                                  hintColor)),
                                                    ),
                                                    style: GoogleFonts.notoSans(
                                                      color: textColor,
                                                    ),
                                                  ),
                                                ),
                                                InkWell(
                                                  onTap: () {
                                                    setState(() {
                                                      if (userRequestData['bidding_high_percentage'] ==
                                                              0 ||
                                                          (double.parse(updateAmount
                                                                      .text
                                                                      .toString()) +
                                                                  ((userDetails['bidding_amount_increase_or_decrease']
                                                                          .toString()
                                                                          .contains(
                                                                              '.'))
                                                                      ? double.parse(userDetails['bidding_amount_increase_or_decrease']
                                                                          .toString())
                                                                      : int.parse(
                                                                          userDetails['bidding_amount_increase_or_decrease']
                                                                              .toString()))) <=
                                                              (double.parse(userRequestData['request_eta_amount'].toString()) +
                                                                  ((double.parse(userRequestData['bidding_high_percentage'].toString()) /
                                                                          100) *
                                                                      double.parse(userRequestData['request_eta_amount'].toString())))) {
                                                        updateAmount.text = (updateAmount
                                                                .text.isEmpty)
                                                            ? (rideList['price']
                                                                    .toString()
                                                                    .contains(
                                                                        '.'))
                                                                ? (double.parse(rideList['price'].toString()) + ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toStringAsFixed(
                                                                        2)
                                                                : (int.parse(rideList['price'].toString()) + ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toString()
                                                            : (updateAmount.text
                                                                    .toString()
                                                                    .contains(
                                                                        '.'))
                                                                ? (double.parse(updateAmount.text.toString()) + ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toStringAsFixed(
                                                                        2)
                                                                : (int.parse(updateAmount.text.toString()) +
                                                                        ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.'))
                                                                            ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString())
                                                                            : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())))
                                                                    .toString();
                                                      }
                                                    });
                                                  },
                                                  child: Container(
                                                    width: media.width * 0.2,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                        color: (userRequestData[
                                                                        'bidding_high_percentage'] ==
                                                                    0 ||
                                                                (double.parse(updateAmount.text.toString()) + ((userDetails['bidding_amount_increase_or_decrease'].toString().contains('.')) ? double.parse(userDetails['bidding_amount_increase_or_decrease'].toString()) : int.parse(userDetails['bidding_amount_increase_or_decrease'].toString()))) <=
                                                                    (double.parse(userRequestData['request_eta_amount']
                                                                            .toString()) +
                                                                        ((double.parse(userRequestData['bidding_high_percentage'].toString()) / 100) *
                                                                            double.parse(userRequestData['request_eta_amount']
                                                                                .toString()))))
                                                            ? (isDarkTheme)
                                                                ? Colors.white
                                                                : Colors.black
                                                            : borderLines,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                media.width *
                                                                    0.04)),
                                                    padding: EdgeInsets.all(
                                                        media.width * 0.025),
                                                    child: Text(
                                                      (userDetails[
                                                                  'bidding_amount_increase_or_decrease']
                                                              .toString()
                                                              .contains('.'))
                                                          ? '+${double.parse(userDetails['bidding_amount_increase_or_decrease'].toString())}'
                                                          : '+${int.parse(userDetails['bidding_amount_increase_or_decrease'].toString())}',
                                                      style: GoogleFonts.notoSans(
                                                          fontSize:
                                                              media.width *
                                                                  fourteen,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: (isDarkTheme)
                                                              ? Colors.black
                                                              : Colors.white),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Container(),
                                    ),
                                    SizedBox(
                                      height: media.width * 0.02,
                                    ),
                                    SizedBox(
                                      width: media.width * 0.9,
                                      child: Button(
                                        onTap: () async {
                                          if (updateAmount.text.isNotEmpty) {
                                            setState(() {
                                              isLoading = true;
                                            });
                                            await FirebaseDatabase.instance
                                                .ref()
                                                .child(
                                                    'bid-meta/${userRequestData["id"]}')
                                                .update({
                                              'price': updateAmount.text,
                                              'updated_at':
                                                  ServerValue.timestamp,
                                            });
                                            await FirebaseDatabase.instance
                                                .ref()
                                                .child(
                                                    'bid-meta/${userRequestData["id"]}/drivers')
                                                .remove();
                                            setState(() {
                                              updateAmount.clear();
                                              isLoading = false;
                                            });
                                          }
                                        },
                                        text: languages[choosenLanguage]
                                            ['text_update'],
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
              )
            : _buildRegularDriverSearchOverlay(media)
        : Container();
  }

  Widget _buildRegularDriverSearchOverlay(Size media) {
    final requestId = userRequestData['id']?.toString();
    if (requestId == null || requestId.isEmpty) {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: StreamBuilder<DatabaseEvent>(
        // «واحد واحد»: the server says whose phone rings (requests/<id>/search)
        // and the rider sees it; no such child: today's screen below
        stream: _waitingSearchStream(requestId),
        builder: (context, searchSnapshot) {
          // «الكابتن المفضل أول»: before the first turn the line may wait for his choice
          final fav = _favoritesFor(requestId);
          Widget overlay() {
            final search = _waitingSearchFrom(requestId, searchSnapshot) ?? _favoritesSearch(fav);
            if (search != null) {
              return _buildWaitingTurns(media, requestId, search,
                  onMenu: _showSearchingRequestMenu,
                  onCancel: _confirmAndCancelSearchingRequest);
            }
            if (_waitingRideId == requestId) _leaveWaitingTurns();
            return _buildTodaysDriverSearch(media, requestId);
          }

          return fav == null ? overlay() : ListenableBuilder(listenable: fav, builder: (context, _) => overlay());
        },
      ),
    );
  }

  Widget _buildTodaysDriverSearch(Size media, String requestId) {
    return StreamBuilder<DatabaseEvent>(
        // Sequential dispatch and the legacy next-driver job still write a
        // single node at this exact path (flat, or nested one level under
        // the request id) - kept so neither regresses.
        stream: LiveQueries.watchQuery('request-meta:$requestId',
            () => FirebaseDatabase.instance.ref('request-meta/$requestId')),
        builder: (context, singlePathSnapshot) {
          return StreamBuilder<DatabaseEvent>(
            // Broadcast dispatch gives each targeted driver their own
            // sibling key ('<requestId>_<driverId>') so one driver's write
            // can't overwrite another's; a query on the shared 'request_id'
            // field every dispatch path stamps on its entries is the only
            // way to collect them all without knowing the driver ids
            // up front.
            stream: LiveQueries.watchQuery(
                'request-meta-by-request:$requestId',
                () => FirebaseDatabase.instance
                    .ref('request-meta')
                    .orderByChild('request_id')
                    .equalTo(requestId)),
            builder: (context, querySnapshot) {
              return StreamBuilder<DatabaseEvent>(
                stream: LiveQueries.watchQuery(
                    'bid-offers:$requestId',
                    () => FirebaseDatabase.instance
                        .ref('bid-meta/$requestId/drivers')),
                builder: (context, offersSnapshot) {
                  return _buildRegularDriverSearchContent(
                    media,
                    _mergeRequestMetaEntries(
                      singlePathSnapshot.data?.snapshot.value,
                      querySnapshot.data?.snapshot.value,
                    ),
                    offersSnapshot.data?.snapshot.value,
                  );
                },
              );
            },
          );
        },
    );
  }

  /// Normalizes every request-meta shape the backend writes - the old flat
  /// single node, the legacy job's node nested one level under the request
  /// id, and broadcast dispatch's sibling-keyed nodes - into one flat map of
  /// driver id to that driver's entry, which is exactly what
  /// [targetedDriverIds]/[prioritizeTargetedDrivers] already expect.
  Map<String, dynamic> _mergeRequestMetaEntries(
    dynamic singlePathValue,
    dynamic queryValue,
  ) {
    Map<String, dynamic> flatten(dynamic value) {
      final entries = <String, dynamic>{};
      if (value is! Map) return entries;
      final map = Map<String, dynamic>.from(value);
      if (map['driver_id'] != null) {
        // Flat shape: the whole map is one driver's entry.
        entries[map['driver_id'].toString()] = map;
        return entries;
      }
      // Nested shape: every child is its own driver entry.
      map.forEach((key, child) {
        if (child is Map) {
          entries[key.toString()] = Map<String, dynamic>.from(child);
        }
      });
      return entries;
    }

    return {
      ...flatten(singlePathValue),
      ...flatten(queryValue),
    };
  }

  Widget _buildRegularDriverSearchContent(
    Size media,
    dynamic requestMetadata,
    dynamic counterOfferMetadata,
  ) {
    final pickupLatitude =
        double.tryParse(userRequestData['pick_lat']?.toString() ?? '') ?? 0;
    final pickupLongitude =
        double.tryParse(userRequestData['pick_lng']?.toString() ?? '') ?? 0;
    final serviceType = etaDetails.isNotEmpty && choosenVehicle != null
        ? etaDetails[choosenVehicle]['type_id']
        : userRequestData['vehicle_type_id'] ?? userRequestData['vehicle_type'];
    final configuredDuration = int.tryParse(
          (userRequestData['maximum_time_for_find_drivers_for_regular_ride'] ??
                  userDetails[
                      'maximum_time_for_find_drivers_for_regular_ride'] ??
                  0)
              .toString(),
        ) ??
        0;
    final remaining =
        int.tryParse(timing?.toString() ?? '') ?? configuredDuration;
    final nearbyCandidates = nearbySearchCandidates(
      source: List<dynamic>.from(driversData),
      serviceType: serviceType,
      transportType: choosenTransportType,
      pickupLatitude: pickupLatitude,
      pickupLongitude: pickupLongitude,
      distanceBetween: (lat1, lon1, lat2, lon2) =>
          calculateDistance(lat1, lon1, lat2, lon2) as double,
    );
    final candidates = prioritizeTargetedDrivers(
      nearbyCandidates,
      requestMetadata,
      counterOfferMetadata,
    );

    // «العروض والبحث» v2: the new screen for a negotiated ride, when the admin turned it on
    if (OffersV2.activeFor(userRequestData, userDetails)) {
      return _OffersV2Overlay(
        drivers: candidates,
        remainingSeconds: max(remaining, 0),
        isRtl: languageDirection == 'rtl',
        onMenu: _showSearchingRequestMenu,
        onSupport: () => guardedPush(context, MaterialPageRoute(builder: (_) => const SupportPage())),
        onAcceptOffer: _acceptRegularCounterOffer,
        onCancel: _confirmAndCancelSearchingRequest,
      );
    }

    return _SearchingDriverOverlay(
      drivers: candidates,
      fare: _resolveRideFare(userRequestData),
      originalFare: _resolveRideFare(userRequestData)?.value ?? 0,
      signupBonusAmount: _signupBonusAmountForCounterOffers(userRequestData),
      remainingSeconds: max(remaining, 0),
      totalSeconds: max(configuredDuration, 1),
      isRtl: languageDirection == 'rtl',
      onMenu: _showSearchingRequestMenu,
      onSupport: () {
        guardedPush(
          context,
          MaterialPageRoute(builder: (_) => const SupportPage()),
        );
      },
      onAcceptOffer: _acceptRegularCounterOffer,
    );
  }

  double _signupBonusAmountForCounterOffers(Map<dynamic, dynamic> request) {
    final available = request['signup_bonus_available'] == true ||
        request['signup_bonus_available'] == 1 ||
        request['signup_bonus_available']?.toString() == '1';
    if (!available) return 0;
    return double.tryParse(request['signup_bonus_amount']?.toString() ?? '') ??
        0;
  }

  Future<bool> _acceptRegularCounterOffer(
    NearbyDriverCandidate driver,
  ) async {
    final offeredFare = driver.counterOffer;
    final requestId = userRequestData['id']?.toString();
    if (offeredFare == null || requestId == null || requestId.isEmpty) {
      return false;
    }
    final originalFare = double.tryParse(
          userRequestData['request_eta_amount']?.toString() ?? '',
        ) ??
        _resolveRideFare(userRequestData)?.value ??
        offeredFare;
    final result = await acceptRequest(jsonEncode({
      'driver_id': driver.driverId,
      'request_id': requestId,
      'accepted_ride_fare': offeredFare,
      'offerred_ride_fare': originalFare,
    }));
    if (result == 'success') {
      await FirebaseDatabase.instance.ref('bid-meta/$requestId').remove();
      return true;
    }
    // The backend refuses a stale offer with its own business message, e.g.
    // when the driver already took another ride. Prefer it over a guess.
    final serverMessage = (result is String &&
            result.isNotEmpty &&
            result != 'failed' &&
            result != 'logout' &&
            result != 'no internet' &&
            result != 'Unable to accept the offer')
        ? result
        : null;
    final message = serverMessage ??
        (result == 'no internet'
            ? (languageDirection == 'rtl'
                ? 'تحقق من اتصال الإنترنت وحاول مجددًا'
                : 'Check your internet connection and try again')
            : (languageDirection == 'rtl'
                ? 'تعذر قبول عرض السائق. حاول مرة أخرى'
                : 'Unable to accept the driver offer. Please try again'));
    // The searching screen can already be mid-transition by the time this
    // resolves (the driver realtime state changed, another card took focus),
    // so ScaffoldMessenger.of(context) is not reliably safe here even behind
    // a mounted check. The app's global, context-free toast is what the rest
    // of the app already uses for this exact class of business error.
    showErrorToast(msg: message);
    return false;
  }

  void _showSearchingRequestMenu() {
    final isRtl = languageDirection == 'rtl';
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Directionality(
          textDirection: isRtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
          child: SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              decoration: BoxDecoration(
                color: page,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: textColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xffFFF0F0),
                      child:
                          Icon(Icons.close_rounded, color: Color(0xffE44747)),
                    ),
                    title: Text(
                      isRtl ? 'إلغاء الطلب' : 'Cancel request',
                      style: GoogleFonts.cairo(
                        color: textColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      isRtl
                          ? 'أوقف البحث عن سائق لهذا الطلب'
                          : 'Stop searching for a driver',
                      style: GoogleFonts.cairo(
                        color: textColor.withValues(alpha: 0.55),
                        fontSize: 11,
                      ),
                    ),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await _confirmAndCancelSearchingRequest();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Pre-accept cancel must show the same admin-configured reason picker
  /// as the post-accept flow (see CancellationSheet /
  /// fetchPreAcceptCancelReasons()) - a plain reason-less confirm dialog
  /// would bypass the treats_as_no_driver_found recovery rule entirely,
  /// since recovery eligibility is decided by which reason was picked.
  Future<void> _confirmAndCancelSearchingRequest() async {
    await fetchPreAcceptCancelReasons();
    if (!mounted) return;
    setState(() {
      _cancelReason = '';
      _cancelCustomReason = '';
      _cancellingError = '';
      _cancelling = true;
    });
  }
}
