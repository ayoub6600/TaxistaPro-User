part of '../booking_confirmation.dart';

mixin _BookingConfirmationController
    on State<BookingConfirmation>, WidgetsBindingObserver, TickerProvider {
  void handleBookingBack(BuildContext context) {
    final leaving = RiderRides.canLeave;
    if (userRequestData.isNotEmpty && userRequestData['accepted_at'] != null && !leaving) return;
    noDriverFound = false;
    stillSearchingForDriver = false;
    pendingRecoveryDriverOffer = null;
    tripReqError = false;
    serviceNotAvailable = false;

    if (widget.type == null && dropConfirmed && !leaving) {
      setState(() {
        dropConfirmed = false;
        promoStatus = false;
        addCoupon = false;
        promoKey.clear();
      });
      return;
    }

    isRentalRide = false;
    if (leaving) {
      // the ride goes on without this page: its card waits on the home page
      timers?.cancel();
      timers = null;
      timing = null;
      RiderRides.leave();
      dropConfirmed = false;
      polyline.clear();
      fmpoly.clear();
    }
    ismulitipleride = false;
    isOutStation = false;
    etaDetails.clear();
    promoKey.clear();
    promoStatus = false;
    addCoupon = false;
    rentalOption.clear();
    myMarker.clear();
    dropStopList.clear();
    addressList.removeWhere((element) => element.id == 'drop');

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const Maps()),
      (_) => false,
    );
  }

  TextEditingController updateAmount = TextEditingController();
  TextEditingController pickerName = TextEditingController();
  TextEditingController pickerNumber = TextEditingController();
  TextEditingController instructions = TextEditingController();
  final ScrollController _cont = ScrollController();
  final Map minutes = {};
  final Map<int, double> _fareOffers = {};
  final Map<int, double> _offerFairQuotes = {};
  bool? _offerScheduledMode;

  bool canAdjustSelectedFare(int index) {
    if (widget.type != null ||
        choosenTransportType != 0 ||
        rentalOption.isNotEmpty ||
        isOutStation ||
        !addressList.any((entry) => entry.type == 'drop') ||
        index >= etaDetails.length) return false;
    final eta = etaDetails[index];
    if (eta['has_discount'] == true) return false;
    if (RidePricingMode.fromService(eta) != RidePricingMode.riderOffer) {
      return false;
    }
    if (eta['rider_offer_supported'] != true) return false;
    // Backend capability gate: the rider fare offer needs the server's signed
    // fare quote (immediate rides) or its scheduled flexible-offer flag. A
    // backend that does not send them cannot accept a proposal, so the
    // stepper stays hidden and booking behaves exactly as before.
    return confirmRideLater
        ? eta['scheduled_flexible_offer'] == true
        : eta['fare_quote_token'] != null;
  }

  double fairFareForService(int index) {
    final eta = etaDetails[index];
    if (confirmRideLater) return scheduledQuotedFare(eta).toDouble();
    return double.tryParse(eta['total']?.toString() ?? '') ?? 0;
  }

  double minimumFareForService(int index) {
    final fair = fairFareForService(index);
    final eta = etaDetails[index];
    if (confirmRideLater) {
      final discount = double.tryParse(
              eta['scheduled_offer_discount_amount']?.toString() ?? '') ??
          0;
      return ((fair - discount).clamp(0.01, fair) * 100).round() / 100;
    }
    final limit = double.tryParse(
            eta['rider_offer_max_discount_percent']?.toString() ?? '') ??
        10;
    return minimumRiderOffer(fair, limit);
  }

  /// «رصيد سابق» before booking (owner 2026-11-25, like Uber): the old negative balance the
  /// captain will collect with this ride (quote field prior_balance_due) when it is paid in cash or
  /// wallet + cash; null otherwise (the wallet alone never collects it)
  /// today's gift on service [index], asked once for its card and for the booking button
  Widget withServiceGift(int index, Widget Function(ServiceGiftQuote? gift) builder) => ServiceGiftLookup(
        zoneTypeId: etaDetails[index]['zone_type_id']?.toString(),
        fare: (canAdjustSelectedFare(index) ? chosenFareForService(index) : null) ?? double.tryParse(etaDetails[index]['total']?.toString() ?? '') ?? 0,
        bidding: RidePricingMode.fromService(etaDetails[index]) != RidePricingMode.fixedFare,
        coupon: etaDetails[index]['has_discount'] == true,
        later: confirmRideLater || widget.type == 1 || isOutStation == true || choosenTransportType != 0,
        builder: (_, gift) => builder(gift),
      );

  /// What he hands over for the ride itself, as the service's card shows it: a coupon and a gift are off a fixed
  /// fare (the button said 10 while the card said 8, owner 2026-12-13). A negotiated fare gets its gift after the
  /// agreement.
  double fareHePays(int index, {ServiceGiftQuote? gift}) {
    final service = etaDetails[index];
    if (canAdjustSelectedFare(index) || RidePricingMode.fromService(service) != RidePricingMode.fixedFare) return chosenFareForService(index);
    final fare = quotedFareForPayment(service, scheduled: confirmRideLater, discounted: service['has_discount'] == true).toDouble();
    return fareAfterGift(service, fare > 0 ? fare : chosenFareForService(index), gift);
  }

  PriorBalanceWords? bookingPriorBalance(int? index, {ServiceGiftQuote? gift}) {
    if (index == null || index < 0 || index >= etaDetails.length) return null;
    try {
      final service = etaDetails[index];
      final split = priorBalanceSplit(
        paymentOpt: paymentOptForSelection(service['payment_type'], payingVia),
        prior: service['prior_balance_due'],
        fare: fareHePays(index, gift: gift),
      );
      if (split == null) return null;
      return PriorBalanceWords(split, service['currency'],
          arabic: choosenLanguage == 'ar');
    } catch (_) {
      return null;
    }
  }

  double? maximumFareForService(int index) {
    if (!confirmRideLater) return null;
    final fair = fairFareForService(index);
    final percent = double.tryParse(
            etaDetails[index]['scheduled_offer_markup_percent']?.toString() ??
                '') ??
        0;
    return (fair * (1 + percent / 100) * 100).round() / 100;
  }

  double chosenFareForService(int index) {
    final fair = fairFareForService(index);
    if (_offerScheduledMode != confirmRideLater) {
      _fareOffers.clear();
      _offerFairQuotes.clear();
      _offerScheduledMode = confirmRideLater;
    }
    if (_offerFairQuotes[index] != fair) {
      _fareOffers.remove(index);
      _offerFairQuotes[index] = fair;
    }
    final minimum = minimumFareForService(index);
    final maximum = maximumFareForService(index);
    return (_fareOffers[index] ?? fair)
        .clamp(minimum, maximum ?? double.infinity)
        .toDouble();
  }

  void changeFareOffer(int index, int direction) {
    final current = chosenFareForService(index);
    final minimum = minimumFareForService(index);
    final maximum = maximumFareForService(index);
    setState(() => _fareOffers[index] =
        steppedFareOffer(current, direction, minimum, maximum));
  }

  double payableFareForSelectedService(Map eta,
      {required bool scheduled, required bool discounted}) {
    if (choosenVehicle is int && canAdjustSelectedFare(choosenVehicle)) {
      return chosenFareForService(choosenVehicle);
    }
    return quotedFareForPayment(eta,
            scheduled: scheduled, discounted: discounted)
        .toDouble();
  }

  /// Wallet is a valid choice for a partial balance only when this service
  /// also exposes the server-supported wallet/cash settlement.
  bool walletCanCoverOrSplit(Map service,
      {required double fare, required double walletBalance}) {
    final methods = service['payment_type']
        .toString()
        .split(',')
        .map((method) => method.trim())
        .where((method) => method.isNotEmpty)
        .toList();
    if (payingVia < 0 || payingVia >= methods.length) return false;
    if (methods[payingVia] != 'wallet') return true;
    // abroad the wallet (other currency) never pays: the ride goes as cash, like the server does
    if (MarketNotice.foreign && methods.contains('cash')) {
      payingVia = methods.indexOf('cash');
      return true;
    }
    // a zero or negative balance (e.g. -89) pays nothing: the rider must pick cash or top up first
    if (walletBalance <= 0) return false;
    return walletBalance >= fare || methods.contains('wallet_and_cash');
  }

  dynamic addressBottom;
  dynamic _addressBottom;
  List myMarker = [];
  Map myBearings = {};
  String _cancelReason = '';
  dynamic _controller;
  late PermissionStatus permission;
  bool bottomChooseMethod = false;
  bool fmPolyGot = false;
  bool islowwalletbalance = false;
  List gesture = [];
  dynamic start;
  final fm.MapController _fmController = fm.MapController();

  late Duration dateDifference;
  int daysDifferenceRoundedUp = 0;

  Location location = Location();
  bool _locationDenied = false;
  LatLng _center = const LatLng(41.4219057, -102.0840772);
  dynamic pinLocationIcon;
  dynamic pinLocationIcon2;
  // sliding car markers (animateCar): one slide and one target per marker id
  final Map<String, AnimationController> _carSlides = {};
  final Map<String, LatLng> _carTargets = {};
  bool _markerFrameQueued = false;
  bool _ontripBottom = false;
  bool _cancelling = false;
  bool _choosePayment = false;
  String _cancelCustomReason = '';
  dynamic timers;
  int _pendingRequestRefreshTick = 0;

  /// The search countdown's second. Only this screen listens to it: a tick used to go through
  /// [valueNotifierBook], which also rebuilds the app root and every open page once a second.
  final ValueNotifier<int> _searchTick = ValueNotifier<int>(0);

  /// What the screen's body listens to: real changes ([valueNotifierBook]) and the countdown.
  late final Listenable _bookingChanges = Listenable.merge([valueNotifierBook.value, _searchTick]);
  bool pendingRecoveryOfferDialogShown = false;
  bool _dateTimePicker = false;
  bool showSos = false;
  bool notifyCompleted = false;
  bool _chooseGoodsType = false;
  dynamic _showInfoInt;
  dynamic _dist;

  /// minutes left as the captain's navigation counts them, or null (no navigation, old, other ride)
  int? _navEtaMin;
  bool _editUserDetails = false;
  String _cancellingError = '';
  GlobalKey iconKey = GlobalKey();
  GlobalKey iconDropKey = GlobalKey();
  GlobalKey iconDistanceKey = GlobalKey();
  var iconDropKeys = {};
  bool _cancel = false;
  List driverBck = [];
  bool currentpage = true;
  final _mapMarkerSC = StreamController<List<Marker>>.broadcast();
  StreamSink<List<Marker>> get _mapMarkerSink => _mapMarkerSC.sink;
  Stream<List<Marker>> get mapMarkerStream => _mapMarkerSC.stream;
  bool dropConfirmed = false;

  bool isOneWayTrip = true;
  bool isFromDate = true;
  String? _lastRouteCameraSignature;
  bool _routeCameraFitScheduled = false;

  /// where the accepted ride's captain is (his Firebase node), for the camera
  LatLng? _captainAt;

  /// the «واحد واحد» waiting screen is up (booking_confirmation_waiting_turns.dart): it moves the camera itself
  bool get _waitingTurnsOn => false;

  /// accepted, not arrived yet: the captain and the pickup (owner 2026-11-28: after the accept the map stayed where the
  /// search left it, or zoomed to 20 on a 20 m box — an empty grey map)
  /// a captain finishing a trip near by comes next: his car, the end of his trip and the way to the rider on the map
  NextDriver? get _nextDriverOnMap {
    if (userRequestData.isEmpty || userRequestData['accepted_at'] != null) return null;
    final next = NextDriver.from(userRequestData['next_driver']);
    return next?.car == null ? null : next;
  }

  LatLng? get _nextDriverPickup {
    final lat = double.tryParse('${userRequestData['pick_lat']}');
    final lng = double.tryParse('${userRequestData['pick_lng']}');
    return lat == null || lng == null || (lat == 0 && lng == 0) ? null : LatLng(lat, lng);
  }

  BitmapDescriptor? _nextEndIcon;
  String? _nextEndWords;

  /// the bubble over the end of his trip, drawn again only when the minutes change
  void _noteNextDriver() {
    final m = _nextDriverOnMap?.tripMinutes;
    final words = m == null ? 'ينزّل زبونه هنا' : 'ينزّل زبونه هنا بعد ${waitingMinutes(m)}';
    if (_nextDriverOnMap?.tripEnd == null || m == 0 || words == _nextEndWords) return;
    _nextEndWords = words;
    unawaited(nextDriverEndIcon(words).then((icon) {
      if (mounted && _nextEndWords == words) setState(() => _nextEndIcon = icon);
    }).catchError((Object _) {}));
  }

  List<LatLng>? _captainComingPoints() {
    final next = _nextDriverOnMap?.points(_nextDriverPickup);
    if (next != null) return next;
    if (userRequestData.isEmpty ||
        userRequestData['accepted_at'] == null ||
        userRequestData['arrived_at'] != null ||
        _captainAt == null) {
      return null;
    }
    final lat = double.tryParse('${userRequestData['pick_lat']}');
    final lng = double.tryParse('${userRequestData['pick_lng']}');
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return [_captainAt!, LatLng(lat, lng)];
  }

  DateTime fromDate = DateTime.now().add(Duration(
      minutes:
          int.parse(userDetails['user_can_make_a_ride_after_x_miniutes'])));
  DateTime? toDate;
  double _isDateTimebottom = -1000;
  dynamic _dateTimeHeight = 0;
  bool nofromdate = false;

  void scheduleRouteCameraFit(Size media) {
    if (_controller == null || mapType != 'google' || widget.type == 1 || _waitingTurnsOn) return;

    final coming = _captainComingPoints();
    final points = coming ?? _routeCameraPoints();
    if (points.length < 2) return;

    // The service chooser shows only a narrow map strip. Fitting both ends
    // can zoom out to a whole continent when an address geocodes badly.
    // Keep the preview centered on the rider's city; the full route can be
    // shown again once the request is underway.
    if (dropConfirmed && userRequestData.isEmpty && !isOutStation) {
      final pickup = addressList.firstWhere(
          (address) => address.type == 'pickup',
          orElse: () => addressList.first);
      final signature = 'service:${pickup.latlng.latitude.toStringAsFixed(5)}:'
          '${pickup.latlng.longitude.toStringAsFixed(5)}';
      if (_lastRouteCameraSignature != signature) {
        _lastRouteCameraSignature = signature;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _controller != null) {
            _controller!
                .animateCamera(CameraUpdate.newLatLngZoom(pickup.latlng, 14));
          }
        });
      }
      return;
    }

    final minLatitude = points.map((point) => point.latitude).reduce(min);
    final maxLatitude = points.map((point) => point.latitude).reduce(max);
    final minLongitude = points.map((point) => point.longitude).reduce(min);
    final maxLongitude = points.map((point) => point.longitude).reduce(max);
    // the captain moves every few seconds: follow him by ~100 m steps, not every metre
    final digits = coming != null ? 3 : 5;
    final signature = [
      if (coming != null) 'captain:${userRequestData['id']}',
      minLatitude.toStringAsFixed(digits),
      maxLatitude.toStringAsFixed(digits),
      minLongitude.toStringAsFixed(digits),
      maxLongitude.toStringAsFixed(digits),
      mapPadding.round(),
    ].join(':');

    if (_lastRouteCameraSignature == signature || _routeCameraFitScheduled) {
      return;
    }
    _routeCameraFitScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (dropConfirmed || userRequestData.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 260));
      }
      _routeCameraFitScheduled = false;
      if (!mounted || _controller == null) return;

      try {
        final latitudeSpan = maxLatitude - minLatitude;
        final longitudeSpan = maxLongitude - minLongitude;
        // the captain coming: only the narrow strip above the sheet shows, so anything wider than ~200 m is a
        // padded bounds fit (a fixed zoom put the pickup under the sheet); closer than that, street level
        final tight = coming != null ? 0.002 : 0.015;
        if (max(latitudeSpan.abs(), longitudeSpan.abs()) < tight) {
          final span = max(latitudeSpan.abs(), longitudeSpan.abs());
          await _controller!.animateCamera(
            CameraUpdate.newLatLngZoom(
              LatLng((minLatitude + maxLatitude) / 2,
                  (minLongitude + maxLongitude) / 2),
              coming != null
                  ? (span < 0.003 ? 16 : 15)
                  : (span < 0.003 ? 15 : 14),
            ),
          );
        } else {
          await _controller!.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(minLatitude, minLongitude),
                northeast: LatLng(maxLatitude, maxLongitude),
              ),
              coming != null ? 40 : 36,
            ),
          );
          final zoom = await _controller!.getZoomLevel();
          if (zoom > 18) await _controller!.moveCamera(CameraUpdate.zoomTo(17));
        }
        _lastRouteCameraSignature = signature;
      } catch (error) {
        debugPrint('Unable to fit booking route: $error');
      }
    });
  }

  List<LatLng> _routeCameraPoints() {
    // polyList is global and can still be the previous trip both before and
    // after booking. Fit the current booking's saved stops instead.
    return bookingRequestCameraPoints(
        userRequestData, addressList.map((address) => address.latlng).toList());
  }

  CameraPosition initialBookingCameraPosition() {
    if (dropConfirmed &&
        userRequestData.isEmpty &&
        !isOutStation &&
        addressList.isNotEmpty) {
      final pickup = addressList.firstWhere(
          (address) => address.type == 'pickup',
          orElse: () => addressList.first);
      return CameraPosition(target: pickup.latlng, zoom: 14);
    }
    final endpoints = bookingRequestCameraPoints(
        userRequestData, addressList.map((address) => address.latlng).toList());
    return initialBookingCameraForRoute(endpoints, _center, dropConfirmed);
  }

  bool _leavingToHome = false;

  /// Replaces the whole stack with Home, once. Called from build(), so it has
  /// to tolerate being asked on every rebuild while the cancel flag is set.
  void _goHomeOnce() {
    if (_leavingToHome) return;
    _leavingToHome = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const Maps()),
          (route) => false);
    });
  }

  @override
  void initState() {
    fmpoly.clear();
    WidgetsBinding.instance.addObserver(this);
    DestinationChangeState.moved.addListener(_onDestinationMoved);
    // «وقفة في النص» added or accepted: the stop marker and the route through it
    MidStopState.moved.addListener(_onDestinationMoved);
    // Weak or lost internet: when the connection comes back, reconcile the
    // ride once (shared with any resume in flight) instead of waiting for the
    // next poll tick.
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final online = !results.contains(ConnectivityResult.none);
      if (online && mounted && userRequestData.isNotEmpty) {
        unawaited(_resume.run(_reconcileAfterResume));
      }
    });
    promoCode = '';
    mapPadding = 0.0;
    promoStatus = null;
    serviceNotAvailable = false;
    tripReqError = false;
    myBearings.clear();
    noDriverFound = false;
    stillSearchingForDriver = false;
    pendingRecoveryDriverOffer = null;
    etaDetails.clear();
    rentalOption.clear();
    currentpage = true;
    selectedGoodsId = '';
    addCoupon = false;
    choosenDateTime = null;
    confirmRideLater = false;
    promoKey.text = '';
    addPetPreferences = false;
    addLuggagePreferences = false;
    // «عدد الركاب»: a new booking starts from one passenger; a change asks the prices again in place
    PassengerCount.reset();
    PassengerCount.reprice = refreshEtaPrices;
    if (widget.type == 1 || widget.type == 2) {
      setState(() {
        dropConfirmed = true;
      });
    } else {
      setState(() {
        dropConfirmed = false;
      });
    }
    if (!ismulitipleride && userRequestData['accepted_at'] != null) {
      userRequestData.clear();
    }
    getLocs();

    super.initState();
  }

  final ResumeReconciler _resume = ResumeReconciler();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// Identity of the nearby-drivers query for the current pickup. Every vehicle
  /// card and the map read the SAME shared native listener through
  /// [nearbyDriversStream]; before, each opened its own copy on every rebuild.
  String _driversNearKey = '';
  Stream<DatabaseEvent> nearbyDriversStream(Query query) =>
      LiveQueries.watchQuery(
        _driversNearKey,
        () => query,
        coalesce: const Duration(milliseconds: 800),
      );
  String? _appliedMapStyleKey;
  bool _resumeRetryScheduled = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // No search countdown or GPS work while in the background; both restart
      // (once) when the app returns.
      timers?.cancel();
      timers = null;
      positionStream?.cancel();
      positionStream = null;
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_onResumed());
    }
  }

  /// Coming back to the app (for example after using the Driver app):
  /// 1. make the screen alive again straight away - locks released, polling
  ///    and GPS restarted - without waiting for the network;
  /// 2. reconcile with the server once, under a hard deadline;
  /// 3. if that keeps failing, rebuild the screen from the server instead of
  ///    leaving the rider on a frozen view.
  Future<void> _onResumed() async {
    _restoreAfterResume();
    final outcome = await _resume.run(_reconcileAfterResume);
    if (!mounted) return;
    switch (outcome) {
      case ResumeOutcome.reconciled:
        break;
      case ResumeOutcome.softFailure:
        _restoreAfterResume();
        _scheduleResumeRetry();
        break;
      case ResumeOutcome.needsReset:
        _controlledStateReset();
        break;
    }
  }

  /// Instant, network-free part of a resume. Safe to run repeatedly: every
  /// step is idempotent (one timer, one location stream, no stacked dialogs).
  void _restoreAfterResume() {
    if (!mounted) return;
    // Busy flags left over from before the app was backgrounded would keep
    // buttons disabled; a real in-flight cancel is single-flight anyway.
    _cancelling = false;
    if (pendingRecoveryOfferDialogShown && !_recoveryDialogOnTop) {
      pendingRecoveryOfferDialogShown = false;
    }
    if (timers == null &&
        userRequestData.isNotEmpty &&
        userRequestData['accepted_at'] == null) {
      timer();
    }
    if (locationAllowed == true &&
        (positionStream == null || positionStream!.isPaused)) {
      positionStreamData();
    }
    setState(() {});
  }

  bool get _recoveryDialogOnTop {
    final route = ModalRoute.of(context);
    return route != null && !route.isCurrent;
  }

  void _scheduleResumeRetry() {
    if (_resumeRetryScheduled) return;
    _resumeRetryScheduled = true;
    Future<void>.delayed(const Duration(seconds: 3), () {
      _resumeRetryScheduled = false;
      if (mounted) unawaited(_onResumed());
    });
  }

  /// The last resort: the server could not be reached or understood twice in a
  /// row, so nothing on this screen can be trusted. Drop every timer and
  /// listener and start over from the same place a cold start does, which
  /// puts the rider on the right screen (Home, the active trip, or the
  /// invoice) from whatever the server says. The app is never restarted.
  void _controlledStateReset() {
    timers?.cancel();
    timers = null;
    positionStream?.cancel();
    positionStream = null;
    requestStreamStart?.cancel();
    requestStreamEnd?.cancel();
    rideStreamStart?.cancel();
    rideStreamUpdate?.cancel();
    requestStreamStart = null;
    requestStreamEnd = null;
    rideStreamStart = null;
    rideStreamUpdate = null;
    _cancelling = false;
    pendingRecoveryOfferDialogShown = false;
    if (_leavingToHome) return;
    _leavingToHome = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LoadingPage()),
          (route) => false);
    });
  }

  /// One authoritative refresh of the ride from the server when the app comes
  /// back, then the UI follows the server: a ride that was cancelled or taken
  /// while away ends the search screen instead of "searching" on stale flags.
  Future<void> _reconcileAfterResume() async {
    if (!mounted) return;
    final key = isDarkTheme == true
        ? 'assets/dark.json'
        : 'assets/map_style_black.json';
    if (key != _appliedMapStyleKey) {
      mapStyle = await rootBundle.loadString(key);
      _appliedMapStyleKey = key;
      _controller?.setMapStyle(mapStyle);
    }
    final wasSearching =
        userRequestData.isNotEmpty && userRequestData['accepted_at'] == null;
    if (userRequestData.isNotEmpty) {
      await refreshUserRequestState(userRequestData['id']?.toString());
    } else {
      await getUserDetails();
    }
    if (!mounted) return;
    if (wasSearching && userRequestData.isEmpty) {
      // The server no longer has this ride (cancelled, expired): stop
      // searching and go Home once, instead of "searching" on stale flags.
      timers?.cancel();
      timers = null;
      _goHomeOnce();
      return;
    }
    if (timers == null &&
        userRequestData.isNotEmpty &&
        userRequestData['accepted_at'] == null) {
      timer();
    }
    if (locationAllowed == true &&
        (positionStream == null || positionStream!.isPaused)) {
      positionStreamData();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    DestinationChangeState.moved.removeListener(_onDestinationMoved);
    MidStopState.moved.removeListener(_onDestinationMoved);
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySub?.cancel();
    _connectivitySub = null;
    if (timers != null) {
      timers?.cancel();
      timers = null;
    }

    _controller?.dispose();
    _controller = null;
    for (final slide in _carSlides.values) {
      slide.dispose();
    }
    _carSlides.clear();
    _searchTick.dispose();

    super.dispose();
  }

//running timer
  timer() {
    _pendingRequestRefreshTick = 0;
    if (isLegacyBiddingSearchRequest(userRequestData, userDetails)) {
      timers?.cancel();
      timers = Timer.periodic(const Duration(seconds: 1), (timer) {
        valueNotifierTimer.incrementNotifier();
      });
    } else {
      timers?.cancel();
      final configuredDuration =
          userRequestData['maximum_time_for_find_drivers_for_regular_ride'] ??
              userDetails['maximum_time_for_find_drivers_for_regular_ride'];
      timing = int.tryParse(configuredDuration?.toString() ?? '') ?? 0;
      // the new search screen: two minutes (the admin's), then «مازلت تدوّر؟» instead of ending it
      final offersV2 = OffersV2.activeFor(userRequestData, userDetails);
      offersV2Asking = false;
      if (offersV2)
        timing = OffersV2.searchSeconds(userRequestData, userDetails);
      // The backend's own no-driver-found dispatch doesn't fire until the
      // dispatch-retry cron has ticked PAST this same duration (it cancels
      // once attempts exceed it, one attempt per ~1-minute tick - so it can
      // take up to a minute longer than this raw duration). Without this
      // margin, whenever recovery is enabled this client timer reaches 0
      // and self-cancels the ride before the backend has even had a chance
      // to flip recovery_active, defeating recovery every time.
      final recoveryEnabled = (int.tryParse(
                  userDetails['missed_ride_recovery_window_seconds']
                          ?.toString() ??
                      '') ??
              0) >
          0;
      if (recoveryEnabled && timing > 0 && !offersV2) {
        timing = timing + 90;
      }
      // «3 محاولات»: the rider's minute to choose after the last round comes before the app's own end
      final rounds = SearchRounds.from(userRequestData['search_rounds']);
      if (rounds != null && !offersV2) {
        timing = max<int>((timing as int?) ?? 0, rounds.totalLeft(DateTime.now().millisecondsSinceEpoch ~/ 1000));
      }
      if (mounted) {
        timers = Timer.periodic(const Duration(seconds: 1), (timer) async {
          // a driver is being arranged on the server: the local countdown must not end this ride
          if (timing != null &&
              timing < 30 &&
              (userRequestData['silent_search'] == true ||
                  userRequestData['next_driver'] is Map)) {
            timing = 30;
          }
          if (timing != null) {
            if (userRequestData.isNotEmpty &&
                userRequestData['accepted_at'] == null &&
                timing > 0) {
              timing--;
              _pendingRequestRefreshTick++;
              if (_pendingRequestRefreshTick % 4 == 0) {
                final requestId = userRequestData['id']?.toString();
                if (requestId != null && requestId.isNotEmpty) {
                  unawaited(refreshUserRequestState(requestId));
                  if (stillSearchingForDriver) {
                    unawaited(_checkForRecoveryDriverOffer(requestId));
                  }
                }
              }
              _searchTick.value++;
            } else if (userRequestData.isNotEmpty &&
                userRequestData['accepted_at'] == null &&
                timing == 0) {
              // v2: the search time is up; ask before ending it (a minute to answer)
              if (offersV2 && !offersV2Asking) {
                offersV2Asking = true;
                timing = 60;
                valueNotifierBook.incrementNotifier();
                return;
              }
              // Missed-ride recovery: before giving up client-side, check
              // whether the backend already kept this ride open for a
              // recovery window instead of cancelling it (see
              // NoDriverFoundNotifyJob/MissedRideRecoveryService). Without
              // this check, this timer would cancel the ride out from under
              // that recovery window every time, regardless of the backend.
              final requestId = userRequestData['id']?.toString();
              if (requestId != null && requestId.isNotEmpty) {
                await refreshUserRequestState(requestId);
              }
              final recoveryWindowSeconds = int.tryParse(
                      userDetails['missed_ride_recovery_window_seconds']
                              ?.toString() ??
                          '') ??
                  0;
              if (userRequestData['recovery_active'] == true &&
                  recoveryWindowSeconds > 0 &&
                  !stillSearchingForDriver) {
                timing = recoveryWindowSeconds;
                setState(() {
                  stillSearchingForDriver = true;
                });
                valueNotifierBook.incrementNotifier();
                return;
              }

              var val = await cancelRequest();

              setState(() {
                noDriverFound = true;
                stillSearchingForDriver = false;
              });

              timer.cancel();
              timers = null;
              timing = null;
              if (val == 'logout') {
                navigateLogout();
              }
            } else {
              timer.cancel();
              timers = null;
              timing = null;
            }
          } else {
            timer.cancel();
            timers = null;
            timing = null;
          }
        });
      }
    }
  }

  /// One driver going "ready" during a recovery window is a proposal, not
  /// an assignment - the rider must confirm before anyone is actually
  /// assigned (see RideRecoveryController::confirmDriver). This surfaces
  /// that choice as soon as it appears; a dialog already open is left alone
  /// rather than stacking a second one on top.
  Future<void> _checkForRecoveryDriverOffer(String requestId) async {
    if (pendingRecoveryOfferDialogShown) return;
    final result = await fetchPendingRecoveryOffers(requestId);
    if (result != 'success' || !mounted) return;
    if (pendingRecoveryOffers.isEmpty) return;

    final offer = pendingRecoveryOffers.first;
    pendingRecoveryOfferDialogShown = true;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(
            choosenLanguage == 'ar' ? 'لقينالك سواق' : 'We found a driver'),
        content: Text(choosenLanguage == 'ar'
            ? 'السواق ${offer['driver_name'] ?? ''} مستعد يوصلك. تأكده؟'
            : 'Driver ${offer['driver_name'] ?? ''} is ready to pick you up. Confirm?'),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await rejectRecoveryDriver(offer['offer_id']);
            },
            child: Text(choosenLanguage == 'ar' ? 'لا، رفض' : 'No, decline'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final requestId = userRequestData['id']?.toString();
              await confirmRecoveryDriver(offer['offer_id']);
              if (requestId != null) {
                await refreshUserRequestState(requestId);
              }
              if (mounted) setState(() {});
            },
            child: Text(choosenLanguage == 'ar' ? 'نعم، أكد' : 'Yes, confirm'),
          ),
        ],
      ),
    );
    pendingRecoveryOfferDialogShown = false;
  }

//create icon

  _capturePng(GlobalKey iconKeys) async {
    dynamic bitmap;

    try {
      RenderRepaintBoundary boundary =
          iconKeys.currentContext!.findRenderObject() as RenderRepaintBoundary;
      ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      var pngBytes = byteData!.buffer.asUint8List();
      bitmap = BitmapDescriptor.fromBytes(pngBytes);
      // return pngBytes;
    } catch (e) {
      debugPrint(e.toString());
    }
    return bitmap;
  }

  addDropMarker() async {
    for (var i = 1; i < addressList.length; i++) {
      var testIcon = await _capturePng(iconDropKeys[i]);
      if (testIcon != null) {
        setState(() {
          myMarker.add(Marker(
              markerId: MarkerId((i + 1).toString()),
              icon: testIcon,
              position: addressList[i].latlng));
        });
      }
    }

    if (widget.type != 1) {
      LatLngBounds bound;
      if (userRequestData.isNotEmpty) {
        if (userRequestData['pick_lat'] > userRequestData['drop_lat'] &&
            userRequestData['pick_lng'] > userRequestData['drop_lng']) {
          bound = LatLngBounds(
              southwest: LatLng(
                  userRequestData['drop_lat'], userRequestData['drop_lng']),
              northeast: LatLng(
                  userRequestData['pick_lat'], userRequestData['pick_lng']));
        } else if (userRequestData['pick_lng'] > userRequestData['drop_lng']) {
          bound = LatLngBounds(
              southwest: LatLng(
                  userRequestData['pick_lat'], userRequestData['drop_lng']),
              northeast: LatLng(
                  userRequestData['drop_lat'], userRequestData['pick_lng']));
        } else if (userRequestData['pick_lat'] > userRequestData['drop_lat']) {
          bound = LatLngBounds(
              southwest: LatLng(
                  userRequestData['drop_lat'], userRequestData['pick_lng']),
              northeast: LatLng(
                  userRequestData['pick_lat'], userRequestData['drop_lng']));
        } else {
          bound = LatLngBounds(
              southwest: LatLng(
                  userRequestData['pick_lat'], userRequestData['pick_lng']),
              northeast: LatLng(
                  userRequestData['drop_lat'], userRequestData['drop_lng']));
        }
      } else {
        if (addressList
                    .firstWhere((element) => element.type == 'pickup')
                    .latlng
                    .latitude >
                addressList
                    .lastWhere((element) => element.type == 'drop')
                    .latlng
                    .latitude &&
            addressList
                    .firstWhere((element) => element.type == 'pickup')
                    .latlng
                    .longitude >
                addressList
                    .lastWhere((element) => element.type == 'drop')
                    .latlng
                    .longitude) {
          bound = LatLngBounds(
              southwest: addressList
                  .lastWhere((element) => element.type == 'drop')
                  .latlng,
              northeast: addressList
                  .firstWhere((element) => element.type == 'pickup')
                  .latlng);
        } else if (addressList
                .firstWhere((element) => element.type == 'pickup')
                .latlng
                .longitude >
            addressList
                .lastWhere((element) => element.type == 'drop')
                .latlng
                .longitude) {
          bound = LatLngBounds(
              southwest: LatLng(
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng
                      .latitude,
                  addressList
                      .lastWhere((element) => element.type == 'drop')
                      .latlng
                      .longitude),
              northeast: LatLng(
                  addressList
                      .lastWhere((element) => element.type == 'drop')
                      .latlng
                      .latitude,
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng
                      .longitude));
        } else if (addressList
                .firstWhere((element) => element.type == 'pickup')
                .latlng
                .latitude >
            addressList
                .lastWhere((element) => element.type == 'drop')
                .latlng
                .latitude) {
          bound = LatLngBounds(
              southwest: LatLng(
                  addressList
                      .lastWhere((element) => element.type == 'drop')
                      .latlng
                      .latitude,
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng
                      .longitude),
              northeast: LatLng(
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng
                      .latitude,
                  addressList
                      .lastWhere((element) => element.type == 'drop')
                      .latlng
                      .longitude));
        } else {
          bound = LatLngBounds(
              southwest: addressList
                  .firstWhere((element) => element.type == 'pickup')
                  .latlng,
              northeast: addressList
                  .lastWhere((element) => element.type == 'drop')
                  .latlng);
        }
      }
      CameraUpdate cameraUpdate = CameraUpdate.newLatLngBounds(bound, 50);
      _controller!.animateCamera(cameraUpdate);
      // CameraUpdate.newCameraPosition(CameraPosition(target: target))
    }
  }

  addMarker() async {
    var testIcon = await _capturePng(iconKey);
    if (testIcon != null) {
      setState(() {
        myMarker.add(Marker(
            markerId: const MarkerId('1'),
            icon: testIcon,
            position: (userRequestData.isEmpty)
                ? addressList
                    .firstWhere((element) => element.type == 'pickup')
                    .latlng
                : LatLng(
                    userRequestData['pick_lat'], userRequestData['pick_lng'])));
      });
    }
  }

  getPoly(change, lat, lng) async {
    fmpoly.clear();
    final Box cacheBox = Hive.box('geocoding_cache');

    if ((userRequestData.isEmpty ||
            userRequestData['accepted_at'] == null ||
            userRequestData['is_driver_arrived'] == 1) &&
        lat == '') {
      for (var i = 1; i < addressList.length; i++) {
        String cacheKey =
            'osrm_polyline_${addressList[i - 1].latlng.latitude},${addressList[i - 1].latlng.longitude}|${addressList[i].latlng.latitude},${addressList[i].latlng.longitude}';

        if (cacheBox.containsKey(cacheKey)) {
          List polyData = List.from(cacheBox.get(cacheKey));
          for (var step in polyData) {
            decodeEncodedPolyline(step);
          }
        } else {
          var api = await http.get(Uri.parse(
              'https://routing.openstreetmap.de/routed-car/route/v1/driving/${addressList[i - 1].latlng.longitude},${addressList[i - 1].latlng.latitude};${addressList[i].latlng.longitude},${addressList[i].latlng.latitude}?overview=false&geometries=polyline&steps=true'));

          if (api.statusCode == 200) {
            List _poly = jsonDecode(api.body)['routes'][0]['legs'][0]['steps'];
            List<String> encodedSteps = [];

            polyline.clear();
            for (var e in _poly) {
              decodeEncodedPolyline(e['geometry']);
              encodedSteps.add(e['geometry']);
            }

            cacheBox.put(cacheKey, encodedSteps);

            double lat = (addressList[0].latlng.latitude +
                    addressList[addressList.length - 1].latlng.latitude) /
                2;
            double lon = (addressList[0].latlng.longitude +
                    addressList[addressList.length - 1].latlng.longitude) /
                2;
            var val = LatLng(lat, lon);
            _fmController.move(fmlt.LatLng(val.latitude, val.longitude), 13);

            setState(() {});
          }
        }
      }
    } else {
      String cacheKey =
          'osrm_polyline_driver_$lat,$lng|${addressList[0].latlng.latitude},${addressList[0].latlng.longitude}';

      if (cacheBox.containsKey(cacheKey)) {
        List polyData = List.from(cacheBox.get(cacheKey));
        for (var step in polyData) {
          decodeEncodedPolyline(step);
        }
      } else {
        var api = await http.get(Uri.parse(
            'https://routing.openstreetmap.de/routed-car/route/v1/driving/$lng,$lat;${addressList[0].latlng.longitude},${addressList[0].latlng.latitude}?overview=false&geometries=polyline&steps=true'));

        if (api.statusCode == 200) {
          List _poly = jsonDecode(api.body)['routes'][0]['legs'][0]['steps'];
          List<String> encodedSteps = [];

          polyline.clear();
          for (var e in _poly) {
            decodeEncodedPolyline(e['geometry']);
            encodedSteps.add(e['geometry']);
          }

          cacheBox.put(cacheKey, encodedSteps);

          double _lat = (addressList[0].latlng.latitude + lat) / 2;
          double _lon = (addressList[0].latlng.longitude + lng) / 2;
          var val = LatLng(_lat, _lon);
          _fmController.move(fmlt.LatLng(val.latitude, val.longitude), 15);

          setState(() {});
        }
      }
    }

    fmPolyGot = false;
  }

  // getPoly(change, lat, lng) async {
  //   fmpoly.clear();
  //   if ((userRequestData.isEmpty ||
  //           userRequestData['accepted_at'] == null ||
  //           userRequestData['is_driver_arrived'] == 1) &&
  //       lat == '') {
  //     for (var i = 1; i < addressList.length; i++) {
  //       var api = await http.get(Uri.parse(
  //           'https://routing.openstreetmap.de/routed-car/route/v1/driving/${addressList[i - 1].latlng.longitude},${addressList[i - 1].latlng.latitude};${addressList[i].latlng.longitude},${addressList[i].latlng.latitude}?overview=false&geometries=polyline&steps=true'));
  //       if (api.statusCode == 200) {
  //         List _poly = jsonDecode(api.body)['routes'][0]['legs'][0]['steps'];
  //         polyline.clear();
  //         for (var e in _poly) {
  //           decodeEncodedPolyline(e['geometry']);
  //         }

  //         double lat = (addressList[0].latlng.latitude +
  //                 addressList[addressList.length - 1].latlng.latitude) /
  //             2;
  //         double lon = (addressList[0].latlng.longitude +
  //                 addressList[addressList.length - 1].latlng.longitude) /
  //             2;
  //         var val = LatLng(lat, lon);
  //         // if(change == true){
  //         _fmController.move(fmlt.LatLng(val.latitude, val.longitude), 13);

  //         setState(() {});
  //       }
  //     }
  //   } else {
  //     var api = await http.get(Uri.parse(
  //         'https://routing.openstreetmap.de/routed-car/route/v1/driving/$lng,$lat;${addressList[0].latlng.longitude},${addressList[0].latlng.latitude}?overview=false&geometries=polyline&steps=true'));
  //     if (api.statusCode == 200) {
  //       List _poly = jsonDecode(api.body)['routes'][0]['legs'][0]['steps'];
  //       polyline.clear();
  //       for (var e in _poly) {
  //         decodeEncodedPolyline(e['geometry']);
  //       }
  //       double _lat = (addressList[0].latlng.latitude + lat) / 2;
  //       double _lon = (addressList[0].latlng.longitude + lng) / 2;
  //       var val = LatLng(_lat, _lon);
  //       // if(change == true){
  //       _fmController.move(fmlt.LatLng(val.latitude, val.longitude), 15);
  //       // }
  //       setState(() {});
  //     } else {}
  //   }
  //   fmPolyGot = false;
  // }

  /// The blue line starts at the car (owner 2026-11-25: it stayed drawn behind
  /// the moving car). Called on every captain location update of the ride.
  void trimActiveRouteToCar(double latitude, double longitude) {
    if (polyline.isEmpty || polyList.length < 2) return;
    final trimmed = trimRouteToCar(polyList, LatLng(latitude, longitude));
    if (identical(trimmed, polyList)) return;
    polyList = trimmed;
    polyline = polyline
        .map((line) => line.polylineId == const PolylineId('active_route')
            ? line.copyWith(pointsParam: trimmed)
            : line)
        .toSet();
  }

//add distance marker
  addDistanceMarker(length) async {
    var testIcon = await _capturePng(iconDistanceKey);
    if (testIcon != null) {
      setState(() {
        if (polyList.isNotEmpty) {
          myMarker.add(Marker(
              markerId: const MarkerId('pointdistance'),
              icon: testIcon,
              position: polyList[length],
              anchor: const Offset(0.0, 1.0)));
        }
      });
    }
  }

  navigateLogout() {
    Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const Login()),
        (route) => false);
  }

//add drop marker
  addPickDropMarker() async {
    if (mapType == 'google') {
      addMarker();
      // Future.delayed(const Duration(milliseconds: 200), () async {
      if (userRequestData.isNotEmpty &&
          userRequestData['is_rental'] != true &&
          userRequestData['drop_address'] != null) {
        addDropMarker();

        if (userRequestData.isEmpty) {
          polyline.add(
            Polyline(
                polylineId: const PolylineId('1'),
                color: buttonColor,
                points: [
                  addressList
                      .firstWhere((element) => element.id == 'pickup')
                      .latlng,
                  addressList
                      .firstWhere((element) => element.id == 'pickup')
                      .latlng
                ],
                geodesic: false,
                width: 5),
          );
          getPolylines('', '', '', '');
        } else {
          polyGot = false;
        }
      } else if (widget.type == null) {
        addDropMarker();
        if (userRequestData.isEmpty) {
          polyline.add(
            Polyline(
                polylineId: const PolylineId('1'),
                color: buttonColor,
                points: [
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng,
                  addressList
                      .firstWhere((element) => element.type == 'pickup')
                      .latlng
                ],
                geodesic: false,
                width: 5),
          );
          await getPolylines('', '', '', '');
        } else {
          polyGot = false;
        }
      } else {
        if (userRequestData.isNotEmpty) {
          CameraUpdate cameraUpdate = CameraUpdate.newLatLng(
              LatLng(userRequestData['pick_lat'], userRequestData['pick_lng']));
          _controller!.animateCamera(cameraUpdate);
        } else {
          CameraUpdate cameraUpdate = CameraUpdate.newLatLng(addressList
              .firstWhere((element) => element.type == 'pickup')
              .latlng);
          _controller!.animateCamera(cameraUpdate);
        }
        polyGot = false;
      }
    } else {
      if (addressList.length > 1 &&
          fmPolyGot == false &&
          userRequestData.isEmpty) {
        fmPolyGot = true;
        double lat = (addressList[0].latlng.latitude +
                addressList[addressList.length - 1].latlng.latitude) /
            2;
        double lon = (addressList[0].latlng.longitude +
                addressList[addressList.length - 1].latlng.longitude) /
            2;
        _center = LatLng(lat, lon);
        _fmController.move(
            fmlt.LatLng(_center.latitude, _center.longitude), 13);
      }
    }
  }

  Future<Uint8List> getBytesFromAsset(String path, int width) async {
    ByteData data = await rootBundle.load(path);
    ui.Codec codec = await ui.instantiateImageCodec(data.buffer.asUint8List(),
        targetWidth: width);
    ui.FrameInfo fi = await codec.getNextFrame();
    return (await fi.image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
  }

//get location permission and location details
  getLocs() async {
    if (signKey == '' || packageName == '') {
      PackageInfo buildKeys = await PackageInfo.fromPlatform();
      signKey = buildKeys.buildSignature;
      packageName = buildKeys.packageName;
    }
    setState(() {
      polyGot = true;
      _center = (userRequestData.isEmpty)
          ? addressList.firstWhere((element) => element.type == 'pickup').latlng
          : LatLng(userRequestData['pick_lat'], userRequestData['pick_lng']);
    });
    if (await geolocs.GeolocatorPlatform.instance.isLocationServiceEnabled()) {
      serviceEnabled = true;
    } else {
      serviceEnabled = false;
    }
    final Uint8List markerIcon;
    final Uint8List markerIcon2;
    if (choosenTransportType == 0) {
      markerIcon = await getBytesFromAsset('assets/images/top-taxi.png', 80);
      pinLocationIcon = BitmapDescriptor.fromBytes(markerIcon);
      markerIcon2 = await getBytesFromAsset('assets/images/bike.png', 40);
      pinLocationIcon2 = BitmapDescriptor.fromBytes(markerIcon2);
    } else {
      markerIcon =
          await getBytesFromAsset('assets/images/deliveryicon.png', 40);
      pinLocationIcon = BitmapDescriptor.fromBytes(markerIcon);
      markerIcon2 = await getBytesFromAsset('assets/images/bike.png', 40);
      pinLocationIcon2 = BitmapDescriptor.fromBytes(markerIcon2);
    }

    // ETA may finish while marker assets are loading. Never clear the chosen
    // default service after the quote has already selected it.
    if (etaDetails.isEmpty) choosenVehicle = null;
    _dist = null;
    _navEtaMin = null;

    if (widget.type == 2 || isOutStation == true) {
      var val = await etaRequest(outstation: isOutStation);
      if (val == 'logout') {
        navigateLogout();
      }
    }
    if (widget.type == 1) {
      var val = await rentalEta();
      if (val == 'logout') {
        navigateLogout();
      }
    }

    permission = await location.hasPermission();

    if (permission == PermissionStatus.denied ||
        permission == PermissionStatus.deniedForever) {
      setState(() {
        locationAllowed = false;
      });
    } else if (permission == PermissionStatus.granted ||
        permission == PermissionStatus.grantedLimited) {
      locationAllowed = true;
      if (locationAllowed == true) {
        if (positionStream == null || positionStream!.isPaused) {
          positionStreamData();
        }
      }
      setState(() {});
    }
// polyGot = true;
    Future.delayed(const Duration(milliseconds: 500), () async {
      await addPickDropMarker();
    });
  }

  void _onMapCreated(GoogleMapController controller) {
    setState(() {
      _controller = controller;
      _controller?.setMapStyle(mapStyle);
    });
  }

  Future<void> _confirmCancellation() async {
    final reason = _cancelReason == 'others'
        ? _cancelCustomReason.trim()
        : _cancelReason.trim();
    // the reason helps us but never stands between the rider and cancelling: an empty one is fine

    setState(() {
      isLoading = true;
      _cancellingError = '';
    });
    final result = await cancelRequestWithReason(reason);
    if (!mounted) return;
    if (result == 'logout') {
      navigateLogout();
      return;
    }
    setState(() {
      isLoading = false;
      _cancelling = false;
    });
  }

  Future<void> _editTripLocation(dynamic from) async {
    final changed = await guardedPush(
      context,
      MaterialPageRoute(builder: (_) => DropLocation(from: from)),
    );
    if (!mounted || changed != true) return;
    setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted) {
      await addPickDropMarker();
    }
  }

  /// «تعديل الوجهة» approved: the flag and the route follow the new destination
  Future<void> _onDestinationMoved() async {
    if (!mounted) return;
    setState(() {
      myMarker.removeWhere((element) => !element.markerId.toString().contains('car'));
      polyline.clear();
      fmpoly.clear();
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    await addPickDropMarker();
    if (mounted && userRequestData.isNotEmpty && (userRequestData['is_driver_arrived'] == 1 || userRequestData['is_trip_start'] == 1)) {
      polyGot = true;
      unawaited(getPolylines('', '', '', ''));
    }
  }

  void _reorderDestinations(int oldIndex, int newIndex) {
    setState(() {
      final moved = addressList.removeAt(oldIndex + 1);
      addressList.insert(newIndex + 1, moved);
    });
    addPickDropMarker();
  }

  void _deleteDestination(int index) {
    setState(() {
      addressList.removeAt(index);
      myMarker.removeWhere(
        (element) => !element.markerId.toString().contains('car'),
      );
    });
    addPickDropMarker();
  }

  /// the trip's prices; [allowed]: the places' check running meanwhile, the prices are shown only after its yes
  Future<void> _confirmTripDetails({Future<bool>? allowed}) async {
    if (isLoading) return;
    choosePets = false;
    chooseLuggages = false;
    setState(() {
      isLoading = true;
      dropStopList.clear();
    });

    for (var i = 1; i < addressList.length; i++) {
      final address = addressList[i];
      dropStopList.add(
        DropStops(
          order: '$i',
          latitude: address.latlng.latitude,
          longitude: address.latlng.longitude,
          pocName: address.name?.toString(),
          pocNumber: address.number?.toString(),
          pocInstruction: address.instructions,
          address: address.address,
        ),
      );
    }

    // booked by voice: the prices he just heard for this same trip, not a second quote
    final heard = widget.type == null && !isOutStation ? VoiceBooking.takeQuote() : null;
    final result = heard != null
        ? takeEtaDetails(heard)
        : widget.type == 1
            ? await rentalEta()
            : await etaRequest(outstation: isOutStation);
    if (!mounted) return;
    if (result == 'logout') {
      navigateLogout();
      return;
    }
    if (allowed != null && !await allowed) {
      // a place we do not go to: its own sheet said why; the trip's details stay as they were
      if (!mounted) return;
      VoiceBooking.want(null);
      setState(() {
        isLoading = false;
        dropConfirmed = false;
        serviceNotAvailable = false;
        tripReqError = false;
      });
      return;
    }
    if (!mounted) return;

    setState(() {
      isLoading = false;
      if (etaDetails.isEmpty) {
        dropConfirmed = false;
        // A specific backend error (tripReqError) already explains what went
        // wrong; only fall back to the generic "no service" message when
        // nothing more specific was reported.
        if (!tripReqError) {
          serviceNotAvailable = true;
        }
      } else {
        dropConfirmed = true;
        if (choosenTransportType == 1) {
          selectedGoodsId = '';
          _chooseGoodsType = true;
        }
      }
    });
  }

  double getBearing(LatLng begin, LatLng end) {
    double lat = (begin.latitude - end.latitude).abs();

    double lng = (begin.longitude - end.longitude).abs();

    if (begin.latitude < end.latitude && begin.longitude < end.longitude) {
      return vector.degrees(atan(lng / lat));
    } else if (begin.latitude >= end.latitude &&
        begin.longitude < end.longitude) {
      return (90 - vector.degrees(atan(lng / lat))) + 90;
    } else if (begin.latitude >= end.latitude &&
        begin.longitude >= end.longitude) {
      return vector.degrees(atan(lng / lat)) + 180;
    } else if (begin.latitude < end.latitude &&
        begin.longitude >= end.longitude) {
      return (90 - vector.degrees(atan(lng / lat))) + 270;
    }

    return -1;
  }

  /// Slides a car marker to its new spot in 1.5 s. One slide per marker: the same spot asked
  /// again while sliding (every rebuild asks) changes nothing, a new spot restarts from where the
  /// car is, each slide has its own controller (disposed at the end), and the map gets one marker
  /// update per frame however many cars move.
  Future<void> animateCar(
      double fromLat,
      double fromLong,
      double toLat,
      double toLong,
      StreamSink<List<Marker>> mapMarkerSink,
      TickerProvider provider,
      markerid,
      markerBearing,
      icon) async {
    final String id = markerid.toString();
    final to = LatLng(toLat, toLong);
    if (_carTargets[id] == to) return;
    _stopCarSlide(id);
    final from = LatLng(fromLat, fromLong);
    final double bearing = getBearing(from, to);

    myBearings[markerBearing.toString()] = bearing;

    Marker carAt(LatLng spot, {double rotation = 0}) => Marker(
        markerId: MarkerId(id),
        position: spot,
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        flat: true,
        rotation: rotation,
        draggable: false);

    myMarker.removeWhere((m) => m is Marker && m.markerId.value == id);
    myMarker.add(carAt(from));
    _queueMarkerFrame(mapMarkerSink);

    final slide = AnimationController(vsync: provider, duration: const Duration(milliseconds: 1500));
    _carSlides[id] = slide;
    _carTargets[id] = to;
    final curve = Tween<double>(begin: 0, end: 1).animate(slide);
    curve.addListener(() {
      final at = myMarker.indexWhere((m) => m is Marker && m.markerId.value == id);
      // the car was taken off the map: its slide ends with it
      if (at < 0) return _endCarSlide(id, slide);
      final v = curve.value;
      myMarker[at] = carAt(
        LatLng(v * toLat + (1 - v) * fromLat, v * toLong + (1 - v) * fromLong),
        rotation: bearing,
      );
      _queueMarkerFrame(mapMarkerSink);
    });
    slide.addStatusListener((status) {
      if (status == AnimationStatus.completed) _endCarSlide(id, slide);
    });
    slide.forward();
    if (userRequestData.isNotEmpty && userRequestData['accepted_at'] != null) {
      if (mapType == 'google') {
        LatLngBounds l2 = await _controller.getVisibleRegion();
        if (l2.contains(LatLng(toLat, toLong))) {
        } else {
          _controller?.animateCamera(
              CameraUpdate.newLatLngZoom(LatLng(toLat, toLong), 18.0));
        }
      } else {
        if (_fmController.camera.visibleBounds
                .contains(fmlt.LatLng(toLat, toLong)) ==
            false) {
          _fmController.move(fmlt.LatLng(toLat, toLong), 16);
        }
      }
    }
  }

  void _stopCarSlide(String id) {
    _carTargets.remove(id);
    _carSlides.remove(id)?.dispose();
  }

  /// Ends a slide from inside its own callbacks: stopped now, disposed once they have returned.
  void _endCarSlide(String id, AnimationController slide) {
    if (!identical(_carSlides[id], slide)) return;
    _carSlides.remove(id);
    _carTargets.remove(id);
    slide.stop();
    scheduleMicrotask(slide.dispose);
  }

  void _queueMarkerFrame(StreamSink<List<Marker>> sink) {
    if (_markerFrameQueued) return;
    _markerFrameQueued = true;
    scheduleMicrotask(() {
      _markerFrameQueued = false;
      if (!_mapMarkerSC.isClosed) sink.add(List<Marker>.of(myMarker.whereType<Marker>()));
    });
  }
}
