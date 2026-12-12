part of '../booking_confirmation.dart';

/// «واحد واحد»: while a ride looks for a captain the rider sees whose phone rings, for how long, and the other near
/// cars dimmed (board approved by the owner 2026-12-03). The server writes requests/<id>/search only for those
/// rides, and only when something changes; no child (a ride with offers, another dispatch mode, an older server):
/// today's searching screen, untouched.
///
/// The native map stays the map: the rings and cars are drawn over it from where its camera is (onCameraMove), the
/// native car markers step aside while this screen is up, and the map's bottom padding follows the sheet.
mixin _BookingConfirmationWaitingTurns on State<BookingConfirmation>, _BookingConfirmationController {
  static const _waitingHold = Duration(milliseconds: 2200);

  /// where the map is now: the rings follow it
  final ValueNotifier<CameraPosition?> _waitingCamera = ValueNotifier(null);

  /// one screen from the search to the accept (the pending overlay hands it to the accepted one: no restart)
  final GlobalKey _waitingKey = GlobalKey();

  /// the ride the turns screen shows; null: today's screen
  String? _waitingRideId;
  WaitingSearch? _waitingLast;
  double? _waitingSheetHeight;
  DateTime? _waitingAcceptedAt;

  /// when the turns screen was last built (it rebuilds every second while it is on screen)
  DateTime? _waitingSeenAt;
  Timer? _waitingHoldTimer;
  AudioPlayer? _waitingAudio;

  /// «الكابتن المفضل أول»: the rider's favourites for the ride that searches now (one at a time)
  FavoritesFirstController? _fav;

  @override
  bool get _waitingTurnsOn => _waitingRideId != null;

  void _onBookingCameraMove(CameraPosition position) => _waitingCamera.value = position;

  Stream<DatabaseEvent> _waitingSearchStream(String rideId) => LiveQueries.watchQuery(
      'ride-search:$rideId', () => FirebaseDatabase.instance.ref('requests/$rideId/search'));

  /// what the child says for [rideId]; null keeps today's screen. A rebuilt stream that has not answered yet keeps
  /// the screen this ride already has (no flash of the old one).
  WaitingSearch? _waitingSearchFrom(String rideId, AsyncSnapshot<DatabaseEvent> snapshot) {
    if (OffersV2.activeFor(userRequestData, userDetails)) return null;
    // (the favourites' choice is the app's own screen, not the server's: never kept for it)
    if (!snapshot.hasData) return _waitingRideId == rideId && _waitingLast?.stage != WaitingStage.choose ? _waitingLast : null;
    return WaitingSearch.fromRtdb(snapshot.data!.snapshot.value);
  }

  /// the favourites of [rideId] (asked once per ride; the controller stops asking by itself). None for
  /// a ride with offers: «واحد واحد» only.
  FavoritesFirstController? _favoritesFor(String rideId) {
    if (OffersV2.activeFor(userRequestData, userDetails)) return null;
    final current = _fav;
    if (current != null && current.rideId == rideId) return current;
    current?.dispose();
    return _fav = FavoritesFirstController(rideId,
        loader: SupplyApi.favorites, picker: SupplyApi.pickFavorites, skipper: SupplyApi.skipFavorites);
  }

  FavoritesFirstController? get _favShown {
    final c = _fav;
    return c != null && c.rideId == _waitingRideId ? c : null;
  }

  /// No search child from the server yet: while the line waits for his choice (or a favourite on a trip
  /// has it as his next ride) the waiting screen shows the choice over the map, with the favourites' cars.
  WaitingSearch? _favoritesSearch(FavoritesFirstController? fav) {
    if (fav == null) return null;
    final phase = fav.phase;
    if (phase != FavPhase.choosing && phase != FavPhase.ringing && phase != FavPhase.accepted) return null;
    final shown = phase == FavPhase.choosing ? fav.favorites : fav.favorites.where((f) => fav.picked.any((p) => p.id == f.id));
    return WaitingSearch.choosing(cars: [
      for (final f in shown)
        if (f.placed && !f.far) WaitingCar(f.lat!, f.lng!),
    ]);
  }

  /// the searching overlay for a ride the server shows turns for
  Widget _buildWaitingTurns(Size media, String rideId, WaitingSearch search, {VoidCallback? onMenu}) {
    if (_waitingRideId != rideId) {
      _endWaitingTurns();
      _waitingRideId = rideId;
      // the admin's games (at most every 5 minutes), as today's screen does
      RideGamesHost.configure().then((_) {
        if (mounted) setState(() {});
      });
      // next frame: the native cars step aside, the map takes the sheet's height
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    _waitingLast = search;
    _waitingSeenAt = DateTime.now();
    if (search.stage == WaitingStage.accepted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startWaitingHold());
    }
    return _waitingScreen(media, search, onMenu: onMenu);
  }

  /// accepted: the same screen for about 2 s (green ring, the line, «قبل طلبك وجاي لك»), then the captain's details
  Widget _buildWaitingAccepted(Size media) {
    final rideId = _waitingRideId!;
    return Positioned.fill(
      child: StreamBuilder<DatabaseEvent>(
        stream: _waitingSearchStream(rideId),
        builder: (context, snapshot) {
          final server = snapshot.hasData ? WaitingSearch.fromRtdb(snapshot.data!.snapshot.value) : null;
          final captain = _captainAt;
          final search = (server?.stage == WaitingStage.accepted
                  ? server!
                  : (_waitingLast ?? const WaitingSearch(stage: WaitingStage.everyone)))
              .accepted(where: captain == null ? null : WaitingCar(captain.latitude, captain.longitude));
          return _waitingScreen(media, search);
        },
      ),
    );
  }

  bool get _showWaitingAccepted =>
      _waitingRideId != null &&
      userRequestData.isNotEmpty &&
      userRequestData['accepted_at'] != null &&
      '${userRequestData['id']}' == _waitingRideId &&
      _waitingHolding;

  bool get _waitingHolding =>
      _waitingAcceptedAt != null &&
      !RideGamesHost.boxOpen &&
      DateTime.now().difference(_waitingAcceptedAt!) < _waitingHold;

  Widget _waitingScreen(Size media, WaitingSearch search, {VoidCallback? onMenu}) {
    final rtl = languageDirection == 'rtl';
    final accepted = search.stage == WaitingStage.accepted;
    final fare = _resolveRideFare(userRequestData);
    final pickLat = double.tryParse('${userRequestData['pick_lat']}');
    final pickLng = double.tryParse('${userRequestData['pick_lng']}');
    if (!accepted) RideGamesHost.sync(context);
    // a round going on when a captain accepts stays on screen
    final games = RideGamesHost.enabledWhileSearching && (!accepted || RideGamesHost.boxOpen);
    // «الكابتن المفضل أول»: his favourites are part of this search
    final fav = _favShown;
    final favPhase = fav?.phase ?? FavPhase.none;
    final ringing = fav == null ? const <FavPick>[] : fav.picked.where((p) => p.ringing).toList();
    final favTurn = favPhase == FavPhase.ringing && search.stage == WaitingStage.turn;
    return WaitingTurnsScreen(
      key: _waitingKey,
      search: search,
      camera: _waitingCamera,
      mapPadding: EdgeInsets.only(
        top: media.height * 0.1 + MediaQuery.of(context).padding.top,
        bottom: (mapPadding as num).toDouble(),
      ),
      pickup: pickLat == null || pickLng == null ? null : LatLng(pickLat, pickLng),
      rtl: rtl,
      price: fare == null ? null : moneyText(fare.value, fare.currency, arabic: rtl),
      onMenu: onMenu,
      onSupport: () => guardedPush(context, MaterialPageRoute(builder: (_) => const SupportPage())),
      onAnother: RiderRides.canLeave ? () => handleBookingBack(context) : null,
      // «⋮» on the sheet opens the same menu as the map's button: «إلغاء الطلب» (owner 2026-12-05)
      onMore: onMenu,
      games: games ? _waitingGames(media) : null,
      onSheetHeight: _onWaitingSheetHeight,
      onCamera: _moveWaitingCamera,
      header: accepted
          ? null
          : favoritesSheetHeader(fav, nearestKm: search.km, nearestRings: search.stage == WaitingStage.turn && search.turn <= 1),
      stepLabels: favPhase == FavPhase.none ? null : (rtl ? FavoritesFirst.stepLabels : FavoritesFirst.stepLabelsEn),
      step: favPhase == FavPhase.none
          ? null
          : switch (search.stage) {
              WaitingStage.choose => 0,
              WaitingStage.turn => favTurn ? 0 : 1,
              WaitingStage.everyone => 2,
              WaitingStage.accepted => 4,
            },
      firstStepMissed: favPhase == FavPhase.missed,
      bubble: favTurn && ringing.isNotEmpty ? (left) => favoritesBubble(ringing, left) : null,
      mapMarks: fav != null && search.stage == WaitingStage.choose
          ? (view) => FavoritesMapMarks(controller: fav, view: view)
          : null,
    );
  }

  /// «العب وأنت تستنى»: the same button and box as today's screen
  Widget _waitingGames(Size media) {
    if (RideGamesHost.boxOpen) {
      return WaitingGamesBox(
        status: RideGamesHost.status,
        controller: RideGamesHost.controller,
        height: (media.height * 0.24).clamp(150.0, 230.0).toDouble(),
        onClose: () => setState(() => RideGamesHost.boxOpen = false),
      );
    }
    return PlayWhileWaitingButton(onTap: () => setState(() => RideGamesHost.boxOpen = true));
  }

  void _onWaitingSheetHeight(double height) {
    if (!mounted || _waitingRideId == null) return;
    if (_waitingSheetHeight != null && (height - _waitingSheetHeight!).abs() < 1) return;
    setState(() => _waitingSheetHeight = height);
  }

  /// the camera glides (1.4 s, as on the board) to what the screen asked for
  Future<void> _moveWaitingCamera(CameraPosition target) async {
    final map = _controller;
    if (map is! GoogleMapController || mapType != 'google') return;
    _waitingCamera.value ??= target;
    try {
      await map.animateCamera(CameraUpdate.newCameraPosition(target), duration: const Duration(milliseconds: 1400));
    } catch (error) {
      debugPrint('waiting camera: $error');
    }
  }

  /// a captain accepted while this screen was up: the phone vibrates, a soft chime, then the hold
  void _startWaitingHold() {
    if (!mounted || _waitingRideId == null || _waitingAcceptedAt != null) return;
    _waitingAcceptedAt = DateTime.now();
    unawaited(HapticFeedback.vibrate());
    unawaited(_playWaitingAccepted());
    _waitingHoldTimer?.cancel();
    _waitingHoldTimer = Timer(_waitingHold + const Duration(milliseconds: 50), () {
      if (mounted) setState(() {});
    });
  }

  Future<void> _playWaitingAccepted() async {
    try {
      final player = _waitingAudio ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource('audio/ride_accepted.mp3'), volume: 0.7);
    } catch (error) {
      debugPrint('waiting chime: $error');
    }
  }

  /// on every rebuild of the booking screen: the ride this screen showed was accepted (the hold, then the
  /// captain), cancelled or replaced (back to normal). Plain field changes: the build that called it reads them.
  void _noteWaitingRide() {
    final rideId = _waitingRideId;
    if (rideId == null) return;
    if (userRequestData.isEmpty ||
        '${userRequestData['id']}' != rideId ||
        '${userRequestData['is_cancelled']}' == '1' ||
        '${userRequestData['is_later']}' == '1') {
      _endWaitingTurns();
      return;
    }
    if (userRequestData['accepted_at'] == null) {
      // the small status card took the search over: it has no turns screen
      if (userRequestData['silent_search'] == true || userRequestData['next_driver'] is Map) _endWaitingTurns();
      return;
    }
    // accepted while the app was away: straight to the captain, no late chime
    final seen = _waitingSeenAt;
    if (_waitingAcceptedAt == null && (seen == null || DateTime.now().difference(seen) > const Duration(seconds: 20))) {
      _endWaitingTurns();
      return;
    }
    _startWaitingHold();
    if (!_waitingHolding) _endWaitingTurns();
  }

  /// the child is gone while the ride still searches (offers turned on, an older node): today's screen again
  void _leaveWaitingTurns() {
    _endWaitingTurns();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _endWaitingTurns() {
    if (_waitingRideId == null && _waitingHoldTimer == null) return;
    _waitingRideId = null;
    _waitingLast = null;
    _waitingSheetHeight = null;
    _waitingAcceptedAt = null;
    _waitingSeenAt = null;
    _waitingHoldTimer?.cancel();
    _waitingHoldTimer = null;
    // the usual camera (captain and pickup, or the route) takes over again
    _lastRouteCameraSignature = null;
  }

  @override
  void dispose() {
    _fav?.dispose();
    _fav = null;
    _waitingHoldTimer?.cancel();
    _waitingCamera.dispose();
    final audio = _waitingAudio;
    if (audio != null) unawaited(audio.dispose());
    super.dispose();
  }
}
