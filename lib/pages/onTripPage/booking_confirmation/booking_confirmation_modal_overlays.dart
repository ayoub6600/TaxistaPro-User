part of '../booking_confirmation.dart';

mixin _BookingConfirmationModalOverlays
    on
        State<BookingConfirmation>,
        _BookingConfirmationController,
        _BookingConfirmationWaitingTurns,
        _BookingConfirmationMarkerSnapshots,
        _BookingConfirmationStatusOverlays,
        _BookingConfirmationSelectionSheet,
        _BookingConfirmationRequestHandler,
        _BookingConfirmationPendingRequest,
        _BookingConfirmationActiveRide {
  /// the trip's details confirmed (his button, or a booking by voice): false when a place is one we do not go to.
  /// Owner 2026-12-19 (slow on a weak network): the places are checked while the prices are asked, no longer one
  /// after the other; the prices (and a press by voice) still wait for the check's yes.
  Future<bool> _confirmTrip() async {
    final pickups = addressList.where((e) => e.type == 'pickup').toList();
    final drops = addressList.where((e) => e.type == 'drop').toList();
    Future<bool> check() async {
      if (isOutStation || pickups.isEmpty) return true;
      for (final drop in drops) {
        if (!mounted || !await destinationAllowed(context, pickups.first.latlng, drop.latlng)) return false;
      }
      return true;
    }

    final allowed = check();
    await _confirmTripDetails(allowed: allowed);
    return await allowed && mounted;
  }

  /// one search sheet from the voice booking's start to the request sent: its radar goes on, never restarts
  final _searchStart = GlobalKey();

  List<Widget> buildModalOverlays(Size media, Query fdb, GeoHasher geo) {
    // chosen by voice (owner 2026-12-15): the screen presses its own button once, with every check it has
    // (the check runs again a moment later: the screen may start its own quote just after its first frame)
    bool ready() => mounted && dropConfirmed && !isLoading && choosenVehicle != null && etaDetails.isNotEmpty;
    // booked by voice (owner 2026-12-18: it stayed on the trip's details): the trip he said is confirmed once,
    // with the same check as the button; its prices then bring the press below
    if (widget.type == null && !dropConfirmed && !isLoading && userRequestData.isEmpty && addressList.isNotEmpty && VoiceBooking.takeConfirm()) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (!await _confirmTrip()) VoiceBooking.want(null); // a place we do not go to: his own screen, as by hand
        Future.delayed(const Duration(seconds: 11), () {
          if (mounted) setState(() {}); // the cover's time is over
        });
      });
    }
    if (VoiceBooking.pressPending && !VoiceBooking.queued && ready()) {
      VoiceBooking.queued = true;
      Future.delayed(const Duration(milliseconds: 250), () {
        VoiceBooking.queued = false;
        if (ready() && VoiceBooking.takePress()) {
          handleRideRequest(media, geo);
          Future.delayed(const Duration(seconds: 11), () {
            if (mounted) setState(() {});
          });
        } else if (mounted) {
          setState(() {});
        }
      });
    }
    return [
      // booked by voice: the trip's details and the prices are never seen; the search sheet is there at once
      if (VoiceBooking.covering && !(isLoading && sendingRideRequest))
        Positioned(top: 0, child: SearchStartSheet(key: _searchStart, rtl: languageDirection == 'rtl')),
      buildNoDriverOverlay(
        onRetry: () async {
          setState(() {
            noDriverFound = false;
          });
          await handleRideRequest(media, geo);
        },
      ),
      buildStillSearchingOverlay(),
      buildTripErrorOverlay(),
      buildServiceUnavailableOverlay(),
      buildLowWalletOverlay(),
      buildPaymentMethodOverlay(),
      buildPendingRequestOverlay(media),
      // «البحث على 3 محاولات» (owner 2026-12-11): a ride now at a set price, while nobody took it
      if (userRequestData.isNotEmpty &&
          userRequestData['id'] != null &&
          userRequestData['accepted_at'] == null &&
          userRequestData['is_later'] != 1 &&
          !OffersV2.activeFor(userRequestData, userDetails) &&
          !noDriverFound)
        Positioned.fill(
          child: SearchRoundsLayer(
            key: ValueKey('rounds-${userRequestData['id']}'),
            rideId: '${userRequestData['id']}',
            onRestart: (seconds) => timing = seconds,
            onLater: () async {
              final val = await cancelRequest();
              timers?.cancel();
              timers = null;
              timing = null;
              if (val == 'logout') {
                navigateLogout();
                return;
              }
              if (mounted) _openRideLater();
            },
          ),
        ),
      // «فيه فلان بعيد عليك»: only while an immediate search has nobody yet (the server decides the rest)
      if (userRequestData.isNotEmpty &&
          userRequestData['id'] != null &&
          userRequestData['accepted_at'] == null &&
          userRequestData['is_later'].toString() != '1' &&
          userRequestData['is_cancelled'].toString() != '1')
        Positioned.fill(child: FarCaptainsPanel(requestId: '${userRequestData['id']}')),
      // booked by voice: the assistant stays over every search screen (offers, «نبي نلغي»)
      if (buildVoiceCompanionLayer() case final voice?) voice,
      // accepted while the waiting screen was up: about 2 s of «قبل طلبك وجاي لك», then the captain's details
      if (_showWaitingAccepted)
        _buildWaitingAccepted(media)
      else
        buildActiveRideSheet(media),
      // over the searching screen and the ride's sheet, under the cards that ask him something
      if (userRequestData.isEmpty || (RiderRides.canLeave && (!_waitingTurnsOn || (userRequestData['accepted_at'] != null && !_showWaitingAccepted))))
        PositionedDirectional(
          top: MediaQuery.of(context).padding.top + 12,
          start: 18,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            BookingBackButton(onPressed: () => handleBookingBack(context)),
            if (RiderRides.canLeave) ...[const SizedBox(width: 8), AnotherRideButton(onPressed: () => handleBookingBack(context))],
          ]),
        ),
      // accepted, not started yet: the pickup point may still move, by agreement with the driver
      if (userRequestData.isNotEmpty &&
          userRequestData['accepted_at'] != null &&
          '${userRequestData['is_trip_start']}' != '1' &&
          userRequestData['is_trip_start'] != true &&
          '${userRequestData['is_completed']}' != '1')
        Positioned(
          top: MediaQuery.of(context).padding.top + 70,
          left: 16,
          right: 16,
          child: PickupChangePanel(
            key: ValueKey('pickup-${userRequestData['id']}'),
            rideId: '${userRequestData['id']}',
            pickup: userRequestData['pick_lat'] == null
                ? null
                : LatLng(double.tryParse('${userRequestData['pick_lat']}') ?? 0,
                    double.tryParse('${userRequestData['pick_lng']}') ?? 0),
            onChanged: () => refreshUserRequestState(),
          ),
        ),
      // «تعديل الوجهة»: the captain changed the destination; «موافق» / «مش موافق»
      if (userRequestData.isNotEmpty && userRequestData['accepted_at'] != null)
        Positioned(
          top: MediaQuery.of(context).padding.top + 70,
          left: 16,
          right: 16,
          child: ValueListenableBuilder<Map<String, dynamic>?>(
            valueListenable: DestinationChangeState.pending,
            builder: (context, change, _) => change == null
                ? const SizedBox.shrink()
                : DestinationProposalCard(
                    key: ValueKey('destination-${change['id']}'),
                    change: change,
                    currency: '${userRequestData['requested_currency_symbol'] ?? 'LYD'}',
                    onAnswered: () => refreshUserRequestState(),
                  ),
          ),
        ),
      // «عدد الركاب»: «الكابتن يقول إنكم 5 أنفار · يزيد 4 دينار · موافق؟» (owner 2026-12-19, same place)
      if (userRequestData.isNotEmpty && PassengersAskCard.shows(userRequestData))
        Positioned(
          top: MediaQuery.of(context).padding.top + 70,
          left: 16,
          right: 16,
          child: PassengersAskCard(
              key: ValueKey('passengers-ask-${userRequestData['passengers_change']?['id']}'), ride: userRequestData, onAnswered: () => refreshUserRequestState()),
        ),
      // «🚕 عداد تاكسيستا»: «الكابتن يبي يخليها بالعداد», the rider answers with one tap (owner 2026-12-11)
      if (userRequestData.isNotEmpty && MeterAskCard.shows(userRequestData))
        Positioned(
          top: MediaQuery.of(context).padding.top + 70,
          left: 16,
          right: 16,
          child: MeterAskCard(key: ValueKey('meter-ask-${userRequestData['id']}'), ride: userRequestData, onAnswered: () => refreshUserRequestState()),
        ),
      // «وقفة في النص»: the captain added a stop; «موافق» / «مش موافق» in 2 minutes (same place as the card above)
      if (userRequestData.isNotEmpty && userRequestData['accepted_at'] != null)
        Positioned(
          top: MediaQuery.of(context).padding.top + 70,
          left: 16,
          right: 16,
          child: ValueListenableBuilder<Map<String, dynamic>?>(
            valueListenable: MidStopState.pending,
            builder: (context, change, _) => change == null
                ? const SizedBox.shrink()
                : MidStopProposalCard(
                    key: ValueKey('mid-stop-${change['id']}'),
                    change: change,
                    currency: userRequestData['requested_currency_symbol'] ?? change['currency'],
                    dropAddress: '${userRequestData['drop_address'] ?? ''}',
                    info: MidStops.info(userRequestData) ?? const {},
                    onAnswered: () => refreshUserRequestState(),
                  ),
          ),
        ),
      (_cancelling == true)
          ? CancellationSheet(
              reasons: cancelReasonsList
                  .where((item) => item is Map && item.isNotEmpty)
                  .toList(),
              selectedReasonId: _cancelReason,
              otherValue: 'others',
              copy: Map<String, dynamic>.from(languages[choosenLanguage]),
              errorText: _cancellingError,
              onReasonSelected: (reason) {
                setState(() {
                  _cancelReason = reason;
                  _cancellingError = '';
                });
              },
              onCustomReasonChanged: (reason) {
                _cancelCustomReason = reason;
                if (_cancellingError.isNotEmpty) {
                  setState(() {
                    _cancellingError = '';
                  });
                }
              },
              onKeepRide: () {
                setState(() {
                  _cancelling = false;
                  _cancellingError = '';
                });
              },
              onConfirmCancellation: _confirmCancellation,
              free: userRequestData['accepted_at'] == null,
              captainLine: _cancelCaptainLine(),
              rideId: userRequestData['id']?.toString(),
            )
          : Container(),
      (_dateTimePicker)
          ? RideDatePickerOverlay(
              minimumDate: DateTime.now().add(
                Duration(
                  minutes: int.parse(
                    userDetails['user_can_make_a_ride_after_x_miniutes'],
                  ),
                ),
              ),
              maximumDate: DateTime.now().add(
                const Duration(days: 4),
              ),
              confirmText: languages[choosenLanguage]['text_confirm'],
              onChanged: (value) {
                choosenDateTime = value;
              },
              onClose: () {
                setState(() {
                  _dateTimePicker = false;
                });
              },
              onConfirm: () {
                setState(() {
                  _dateTimePicker = false;
                });
              },
            )
          : const SizedBox.shrink(),
      (_isDateTimebottom >= 0)
          ? RideScheduleSheet(
              height: _dateTimeHeight,
              isOneWay: isOneWayTrip,
              isSelectingOutbound: isFromDate,
              outboundDate: fromDate,
              returnDate: toDate,
              minimumOutboundDate: DateTime.now().add(
                Duration(
                  minutes: int.parse(
                    userDetails['user_can_make_a_ride_after_x_miniutes'],
                  ),
                ),
              ),
              copy: languages[choosenLanguage],
              onDismiss: () {
                setState(() {
                  _dateTimeHeight = 0;
                });
                Future.delayed(
                  const Duration(milliseconds: 220),
                  () {
                    if (mounted) {
                      setState(() {
                        _isDateTimebottom = -1000;
                      });
                    }
                  },
                );
              },
              onSelectOutbound: () {
                setState(() {
                  isFromDate = true;
                  toDate = null;
                });
              },
              onSelectReturn: () {
                setState(() {
                  isFromDate = false;
                  toDate = fromDate.add(
                    const Duration(
                      days: 1,
                      minutes: 10,
                    ),
                  );
                });
              },
              onOutboundChanged: (value) {
                fromDate = value;
              },
              onReturnChanged: (value) {
                toDate = value;
              },
              onContinue: () {
                if (!isOneWayTrip && toDate == null) {
                  setState(() {
                    isFromDate = false;
                    toDate = fromDate.add(
                      const Duration(
                        days: 1,
                        minutes: 10,
                      ),
                    );
                  });
                  return;
                }

                setState(() {
                  nofromdate = true;
                  _dateTimeHeight = 0;
                });
                if (toDate != null) {
                  dateDifference = toDate!.difference(fromDate);
                  daysDifferenceRoundedUp =
                      (dateDifference.inHours / 24).ceil();
                }
                Future.delayed(
                  const Duration(milliseconds: 220),
                  () {
                    if (mounted) {
                      setState(() {
                        _isDateTimebottom = -1000;
                      });
                    }
                  },
                );
              },
            )
          : const SizedBox.shrink(),
      (showSos)
          ? SosSheet(
              copy: languages[choosenLanguage],
              contacts: sosData,
              notificationSent: notifyCompleted,
              onClose: () {
                setState(() {
                  notifyCompleted = false;
                  showSos = false;
                });
              },
              onNotifyAdmin: () async {
                setState(() {
                  notifyCompleted = false;
                });
                final sent = await notifyAdmin();
                if (mounted && sent == true) {
                  setState(() {
                    notifyCompleted = true;
                  });
                }
              },
              onCall: makingPhoneCall,
            )
          : const SizedBox.shrink(),
      (_locationDenied)
          ? LocationPermissionSheet(
              message: languages[choosenLanguage]['text_open_loc_settings'],
              openSettingsText: languages[choosenLanguage]
                  ['text_open_settings'],
              doneText: languages[choosenLanguage]['text_done'],
              onClose: () {
                setState(() {
                  _locationDenied = false;
                });
              },
              onOpenSettings: perm.openAppSettings,
              onDone: () {
                setState(() {
                  _locationDenied = false;
                });
                if (locationAllowed &&
                    (positionStream == null || positionStream!.isPaused)) {
                  positionStreamData();
                }
              },
            )
          : const SizedBox.shrink(),
      !VoiceBooking.covering &&
              ((!_chooseGoodsType && userRequestData.isEmpty && addressList.isNotEmpty && choosenTransportType == 1) ||
                  (!dropConfirmed && userRequestData.isEmpty))
          ? TripDetailsSheet(
              addresses: addressList,
              copy: languages[choosenLanguage],
              isRtl: languageDirection == 'rtl',
              canAddStop: addressList.length < 5 && widget.type != 1,
              onAddStop: () {
                _editTripLocation('add stop');
              },
              onEdit: (index) {
                _editTripLocation(index);
              },
              onDelete: _deleteDestination,
              onReorder: _reorderDestinations,
              onConfirm: _confirmTrip,
            )
          : const SizedBox.shrink(),
      (_editUserDetails)
          ? RiderContactSheet(
              copy: languages[choosenLanguage],
              nameController: pickerName,
              numberController: pickerNumber,
              instructionsController: instructions,
              onClose: () {
                setState(() {
                  _editUserDetails = false;
                });
              },
              onPickContact: () async {
                final picked = await guardedPush(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const PickContact(from: '1'),
                  ),
                );
                if (mounted && picked == true) {
                  setState(() {
                    pickerName.text = pickedName;
                    pickerNumber.text = pickedNumber;
                  });
                }
              },
              onConfirm: () {
                setState(() {
                  addressList[0].name = pickerName.text.trim();
                  addressList[0].number = pickerNumber.text.trim();
                  addressList[0].instructions = instructions.text.trim().isEmpty
                      ? null
                      : instructions.text.trim();
                  _editUserDetails = false;
                });
              },
            )
          : const SizedBox.shrink(),
      if (_cancel)
        BookingStatusSheet(
          title: languages[choosenLanguage]['text_cancel_confirmation'],
          actionLabel: languages[choosenLanguage]['text_confirm'],
          secondaryActionLabel: languages[choosenLanguage]['text_cancel'],
          icon: Icons.cancel_outlined,
          onSecondaryAction: () {
            setState(() {
              _cancel = false;
            });
          },
          onAction: () async {
            setState(() {
              isLoading = true;
            });
            final result = await cancelRequest();
            updateAmount.clear();
            if (!mounted) return;
            if (result == 'logout') {
              navigateLogout();
              return;
            }
            setState(() {
              isLoading = false;
              _cancel = false;
            });
            // «ليش ألغيت؟»: one optional tap, with «تخطي»
            if (result == 'success') showQuickCancelReason(context);
          },
        ),
      (requestCancelledByDriver == true)
          ? BookingStatusSheet(
              title: languages[choosenLanguage]['text_drivercancelled'],
              actionLabel: languages[choosenLanguage]['text_ok'],
              icon: Icons.event_busy_rounded,
              onAction: () async {
                setState(() {
                  requestCancelledByDriver = false;
                  if (userRequestData['is_bid_ride'].toString() == '1') {
                    userRequestData = {};
                  }
                });
                if (!context.mounted) return;
                Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const Maps(),
                  ),
                  (_) => false,
                );
              },
            )
          : Container(),
      (isLoading == true)
          ? Positioned(
              top: 0,
              // re-sending a booking whose answer never arrived: say so, and that it is safe
              child: ValueListenableBuilder<int>(
                valueListenable: BookingSend.attempt,
                // the ride on its way: the search sheet at once over the map (owner 2026-12-19), the weak network said
                builder: (context, attempt, _) => sendingRideRequest
                    ? SearchStartSheet(key: _searchStart, attempt: attempt, attempts: BookingSend.attempts, rtl: languageDirection == 'rtl')
                    : attempt < 2
                        ? const Loading()
                        : Loading(
                            message: languageDirection == 'rtl' ? 'الإنترنت ضعيف…' : 'Weak internet…',
                            submessage: languageDirection == 'rtl'
                                ? 'نعيد إرسال طلبك (المحاولة $attempt من ${BookingSend.attempts}). طلبك لن يتكرر ولن يضيع.'
                                : 'Sending your booking again (try $attempt of ${BookingSend.attempts}). It will not be duplicated or lost.',
                          ),
              ),
            )
          : Container(),
      (internet == false)
          ? Positioned(
              top: 0,
              child: NoInternet(
                onTap: () {
                  setState(() {
                    internetTrue();
                  });
                },
              ))
          : Container(),
      buildPickupMarkerSnapshot(media),
      buildDropMarkerSnapshots(media),
      buildDistanceMarkerSnapshot(media)
    ];
  }

  /// «الكابتن خالد جاي ليك» on the cancel sheet once a captain accepted
  String? _cancelCaptainLine() {
    if (userRequestData['accepted_at'] == null) return null;
    final d = userRequestData['driverDetail'];
    final name = d is Map && d['data'] is Map ? '${d['data']['name'] ?? ''}'.trim().split(' ').first : '';
    if (name.isEmpty) return null;
    final rtl = languageDirection == 'rtl';
    if (userRequestData['is_driver_arrived'] == 1) return rtl ? 'الكابتن $name وصل ويستنى فيك' : 'Captain $name arrived and is waiting';
    return rtl ? 'الكابتن $name جاي ليك' : 'Captain $name is on the way';
  }
}
