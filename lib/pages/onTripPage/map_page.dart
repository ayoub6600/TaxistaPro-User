// ignore_for_file: deprecated_member_use, prefer_typing_uninitialized_variables

import '../intercity/intercity_link.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import '../../growth/growth_api.dart';
import '../../growth/my_gifts_page.dart';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart' as geolocs;
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as fmlt;
import 'package:location/location.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart' as perm;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/pages/onTripPage/debouncer.dart';
import 'package:uuid/uuid.dart';
import 'package:vector_math/vector_math.dart' as vector;

import '../../functions/functions.dart';
import '../../functions/rider_rides.dart';
import 'home/live_rides_card.dart';
import 'invoice.dart';
import '../../supply/home_captains.dart';
import '../../favorites/favorites_first.dart' show FavCaptain;
import '../../favorites/favorite_map_pins.dart';
import '../../supply/home_car_sync.dart';
import '../../functions/api_guard.dart';
import '../../functions/live_queries.dart';
import '../../functions/geohash.dart';
import '../../functions/notifications.dart';
import '../../functions/support_chat_link.dart';
import '../../functions/intercity_api.dart';
import '../intercity/intercity_flow.dart';
import '../../functions/parcel_api.dart';
import '../parcels/delivery_chooser.dart';
import '../../jibli/jibli_api.dart' show JibliHomeCache;
import '../../jibli/jibli_call_watch.dart';
import '../../jibli/jibli_models.dart' show JibliHome;
import '../../functions/tow_api.dart';
import '../tow/tow_page.dart';
import '../../functions/freight_api.dart';
import '../freight/freight_page.dart';
import '../../styles/styles.dart';
import '../../translations/translation.dart';
import '../../widgets/clippers.dart';
import '../../widgets/widgets.dart';
import '../NavigatorPages/notification.dart';
import '../NavigatorPages/active_rider_bookings.dart';
import '../NavigatorPages/upcoming_scheduled_rides.dart';
import '../../trips/driver_changed.dart';
import '../../trips/driver_changed_card.dart';
import 'map_page/widgets/scheduled_offer_banner.dart';
import 'map_page/widgets/home_campaign_counter.dart';
import 'ongoingrides.dart';
import '../loadingPage/loading.dart';
import '../login/login.dart';
import '../navDrawer/nav_drawer.dart';
import '../noInternet/noInternet.dart';
import 'booking_confirmation.dart';
import 'drop_loc_select.dart';
import '../../places/place_search.dart';
import 'home_sheet/home_places_sheet.dart';
import 'home_sheet/home_services.dart';
import 'home_sheet/rider_home_sheet.dart';
import '../../growth/gift_widgets.dart';
import 'widgets/rider_mascot_marker.dart';
import 'map_page/widgets/map_advertisement_banner.dart';
import 'map_page/widgets/map_floating_menu_button.dart';
import '../../growth/daily_gift/daily_gift_bar.dart';
import 'map_page/widgets/map_recenter_button.dart';
import 'map_page/widgets/trip_selection_panel.dart';
import 'widgets/signup_welcome_gift_dialog.dart';
import 'map_launch/map_launch_coordinator.dart';
import 'map_launch/taxi_launch_overlay.dart';
import '../../navigation/guarded_navigation.dart';
import '../../functions/calls/admin_call_controller.dart';
import '../../update/update_gate.dart' show riderHomeUpdateHook;
import '../../functions/pulse_api.dart';
import '../../functions/recurring_api.dart';
import '../../functions/recurring_push.dart';
import '../../functions/service_zones.dart';
import '../../functions/market_switch.dart';
import '../../functions/open_ride_sheet.dart';
import '../recurring/recurring_home_banner.dart';
import '../../community/rewards_page.dart';
import '../../functions/schedule_time.dart';
import '../recurring/recurring_rides_page.dart' show RecurringLink, RecurringRidesPage;
import '../../contests/contests_api.dart';
import '../../posts/post_home_card.dart';
import '../../posts/posts_api.dart';
import '../../ambassadors/ambassadors_api.dart';
import '../../ambassadors/ambassador_home_card.dart';
import '../../posts/posts_pages.dart' show PostLink, PostsFeedPage;
import '../NavigatorPages/walletpage.dart';
import '../NavigatorPages/referral.dart';
import '../NavigatorPages/support.dart';
import '../../contests/contests_pages.dart';
import '../../chatflex/chatflex_link.dart';
import '../../voice_assistant/voice_booking.dart';
import '../../voice_assistant/voice_home_entry.dart';
import 'package:taxista/widgets/loading.dart';
// ignore: depend_on_referenced_packages

part 'map_page/map_animation.dart';
part 'map_page/map_blocking_overlays.dart';
part 'map_page/map_canvas.dart';
part 'map_page/map_collapsed_sheet.dart';
part 'map_page/map_destination_state.dart';
part 'map_page/map_destination_sheet.dart';
part 'map_page/map_expanded_sheet.dart';
part 'map_page/map_home_bottom_sheet.dart';
part 'map_page/map_home_overlays.dart';
part 'map_page/map_home_state.dart';
part 'map_page/map_location_services.dart';
part 'map_page/map_main_content.dart';
part 'map_page/map_permission_states.dart';
part 'map_page/map_pickup_adjust.dart';
part 'map_page/map_recovery_offer.dart';
part 'map_page/map_search_results.dart';
part 'map_page/map_system_overlays.dart';
part 'map_page/map_view.dart';

class Maps extends StatefulWidget {
  const Maps({super.key, this.animateColdLaunch = false});

  final bool animateColdLaunch;

  @override
  State<Maps> createState() => _MapsState();
}

dynamic serviceEnabled;
dynamic currentLocation;
LatLng center = const LatLng(41.4219057, -102.0840772);
String mapStyle = '';
List myMarkers = [];
Set<Marker> markers = {};
String dropAddressConfirmation = '';
List<AddressList> addressList = <AddressList>[];
dynamic favLat;
dynamic favLng;
String favSelectedAddress = '';
String favName = 'Home';
String favNameText = '';
bool requestCancelledByDriver = false;
bool cancelRequestByUser = false;
bool logout = false;
bool deleteAccount = false;
int choosenTransportType =
    (userDetails['enable_modules_for_applications'] == 'both' ||
            userDetails['enable_modules_for_applications'] == 'taxi')
        ? 0
        : 1;
String transportType = 'Taxi';
bool isOutStation = false;
bool isRentalRide = false;
String infoMessage = '';

TextEditingController pickupAddressController = TextEditingController();
TextEditingController dropAddressController = TextEditingController();

class _MapsState extends State<Maps>
    with WidgetsBindingObserver, TickerProviderStateMixin {
// dynamic _currentCenter;
  // One destination-entry tap (where to / home / work / recent) at a time.
  final ExclusiveRunner _destinationEntry = ExclusiveRunner();
  LatLng _centerLocation = const LatLng(41.4219057, -102.0840772);
  LatLng? _carsCenter; // where the home map's car query is centred (follows the pin)
  final _debouncer = Debouncer(milliseconds: 1000);

  bool ischanged = false;

  // the home map's sliding cars (map_animation.dart): one slide and one target per marker id
  final Map<String, AnimationController> _carSlides = {};
  final Map<String, LatLng> _carTargets = {};
  bool _carsFrameQueued = false;
  String? _sessionToken;

  /// the search's answer under «وين ماشي؟», the row being opened, and the last place he chose there (the map opens on it)
  List<FoundPlace> _found = const [];
  String? _openingPlace;
  ({String address, LatLng at})? _chosenPlace;
  final TextEditingController _pickupSearchController = TextEditingController();
  DateTime? _lastDestinationFieldTapAt;
  bool _loading = false;
  bool _pickaddress = false;
  bool _dropaddress = false;
  bool _locationDenied = false;

  /// True while the map moves under the pickup pin in «من أين» (pickup-adjust mode) - drives the
  /// mascot's speech bubble between "يحدد نقطة اللقاء" and the rider's name.
  bool _isPickingLocation = false;

  /// «من أين»: the only time moving the map moves the pickup. Everywhere else on this page the
  /// pickup is the phone's own place and panning or zooming asks nobody for an address
  /// (owner 2026-11-24, Google Maps cost).
  bool _pickupAdjust = false;

  /// the pickup was chosen by the rider (pin, search, a saved place) rather than the phone's place
  bool _pickupByHand = false;
  String? _adjustAddress;
  LatLng? _adjustAskedAt;

  /// the home sheet is pulled up: the cards at the top step aside
  final ValueNotifier<bool> _homeSheetExpanded = ValueNotifier(false);

  /// the mascot + the rider's name as one map marker, made once per name
  BitmapDescriptor? _mascotIcon;
  String? _mascotIconName;
  int gettingPerm = 0;

  late geolocs.LocationPermission permission;
  Location location = Location();
  String state = '';
  dynamic _controller;
  final MapLaunchCoordinator _launchCoordinator = MapLaunchCoordinator();
  bool _mapReadyForLaunch = false;
  bool _showLaunchOverlay = false;
  final fm.MapController _fmController = fm.MapController();
  Map myBearings = {};

  dynamic pinLocationIcon;
  dynamic deliveryIcon;
  dynamic bikeIcon;
  dynamic userLocationIcon;
  bool favAddressAdd = false;
  bool contactus = false;
  bool _isDarkTheme = false;
  List gesture = [];
  dynamic start;
  final _mapMarkerSC = StreamController<List<Marker>>();
  StreamSink<List<Marker>> get _mapMarkerSink => _mapMarkerSC.sink;
  Stream<List<Marker>> get carMarkerStream => _mapMarkerSC.stream;


  /// Drives the Home recovery-offer card's countdown and its periodic
  /// backend re-check - the Home screen has no other periodic timer to
  /// reuse, and the countdown needs a per-second tick regardless.
  Timer? _recoveryOfferTicker;
  int _recoveryOfferTickCount = 0;
  String? _openingRide; // a live ride being opened from its card

  /// The rider's own first name for the confirmed-pickup bubble, falling
  /// back to a generic greeting if the profile has no name yet.
  String _riderFirstName() {
    final name = userDetails['name']?.toString().trim();
    if (name == null || name.isEmpty) {
      return languageDirection == 'rtl' ? 'أنت' : 'You';
    }
    return name.split(' ').first;
  }

  void _onMapCreated(GoogleMapController controller) {
    setState(() {
      _controller = controller;
      _controller?.setMapStyle(mapStyle);
      _mapReadyForLaunch = true;
    });
  }

  void _startColdLaunchCamera() {
    if (!widget.animateColdLaunch || _controller is! GoogleMapController) {
      return;
    }
    unawaited(_launchCoordinator.animateToLocation(
      controller: _controller as GoogleMapController,
      target: currentLocation is LatLng ? currentLocation as LatLng : center,
    ));
  }

  void _startRecurringEntry() {
    if (mounted) runDestinationEntryOnce(() => prepareDestinationEntry(MediaQuery.sizeOf(context)));
  }

  @override
  void initState() {
    super.initState();
    _showLaunchOverlay = widget.animateColdLaunch;
    RecurringApi.startNew.addListener(_startRecurringEntry);
    _isDarkTheme = isDarkTheme;
    WidgetsBinding.instance.addObserver(this);
    // a gift link that opened the app before sign-in: open «هداياي» on it now
    final pendingGift = GrowthLinks.pendingRef;
    if (pendingGift != null) {
      GrowthLinks.pendingRef = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => MyGiftsPage(highlightRef: pendingGift)));
      });
    }
    choosenTransportType =
        (userDetails['enable_modules_for_applications'] == 'both' ||
                userDetails['enable_modules_for_applications'] == 'taxi')
            ? 0
            : 1;
    addressList.removeWhere((element) => element.type == 'drop');
    // «نبض تاكسيستا»: a tapped routine reminder fills the usual destination here; the rider
    // still confirms the booking himself. The open app reports where it is only if reminders are on.
    PulseBookingIntent.pending.addListener(_onPulseIntent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPulseIntent());
    PulsePresence.refreshConsent().then((_) => PulsePresence.report());

    getLocs();
    // voice calls: CallKit events, this iPhone's VoIP token, "this version can take calls", a
    // call answered on the lock screen while the app was starting
    unawaited(AdminCallController.instance.init());
    unawaited(getActiveRiderBookings());
    unawaited(refreshPromotionCampaigns().then((_) {
      if (mounted) {
        setState(() {});
        unawaited(_showSignupWelcomeGiftOnce());
      }
    }));
    // "A driver priced your scheduled ride": one light check on arrival; after
    // that it is kept current by the push notification and the resume reconcile.
    unawaited(refreshScheduledOfferSummary());
    // the badge only: what the administration sent stays unread until the chat is opened
    getadminCurrentMessages(markRead: false);
    // a notification tapped before the home screen was up (cold start): open its conversation now
    WidgetsBinding.instance.addPostFrameCallback((_) => SupportChatLink.appReady());
    // «رحلاتي المتكررة»: tomorrow's question on the home screen, and a reminder tapped before home was up
    RecurringApi.rides.addListener(_onRecurringRides);
    RecurringPush.lastAnswer.addListener(_onRecurringAnswer);
    unawaited(RecurringApi.refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => RecurringLink.appReady());
    // «مسابقات تاكسيستا»: the card on the home screen, and a result push or share link tapped before home was up
    ContestsApi.homePost.addListener(_onRecurringRides);
    unawaited(ContestsApi.refreshHome());
    WidgetsBinding.instance.addPostFrameCallback((_) => ContestLink.flush());
    // «ربط شات فلكس» asked before sign-in
    WidgetsBinding.instance.addPostFrameCallback((_) => ChatFlexLinks.flush(appNavigatorKey.currentState));
    // «منشورات تاكسيستا»: the newest post's card, and a post push tapped before home was up
    PostsApi.homePost.addListener(_onRecurringRides);
    unawaited(PostsApi.refreshHome());
    // «سفراء تاكسيستا»: the menu item and the campaign card
    AmbassadorsApi.homeCard.addListener(_onRecurringRides);
    unawaited(AmbassadorsApi.refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => PostLink.flush());
    WidgetsBinding.instance.addPostFrameCallback((_) => IntercityLink.flush());
    // «جيب لي»: a missing item's push tapped before home was up opens its order
    WidgetsBinding.instance.addPostFrameCallback((_) => JibliCallWatch.flush());
    unawaited(fetchPendingRecoveryOfferForRider().then((_) {
      if (mounted) setState(() {});
    }));
    startRecoveryOfferTicker();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(requestNotificationPermissionIfNeeded());
    });
  }

  // One reconcile per foreground return, however many lifecycle events the OS
  // delivers. Everything here is idempotent: no timer or listener is created
  // unless it does not already exist.
  /// [focusRideId]: a tapped «تبدّل كابتن رحلتك» push opens the list at that ride
  void _openScheduledOffers({String? focusRideId}) {
    guardedPush(
        context,
        MaterialPageRoute(
            builder: (_) => UpcomingScheduledRidesPage(focusRideId: focusRideId))).then((_) {
      // Coming back from the page: the answer may have changed the banner.
      if (mounted) unawaited(refreshScheduledOfferSummary(force: true));
    });
  }

  final ResumeReconciler _resume = ResumeReconciler();
  String? _appliedMapStyleKey;
  bool _resumeRetryScheduled = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Nothing in the background needs this page's polling or the GPS.
      _recoveryOfferTicker?.cancel();
      _recoveryOfferTicker = null;
      positionStream?.cancel();
      positionStream = null;
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_onResumed());
    }
  }

  /// Back from another app: make the page alive at once (no waiting on the
  /// network), then reconcile once under a hard deadline. Home has nowhere
  /// safer to reset to, so a failed reconcile just releases every lock and
  /// tries again a little later.
  Future<void> _onResumed() async {
    unawaited(PostsApi.refreshHome());
    unawaited(ContestsApi.refreshHome());
    unawaited(AmbassadorsApi.refresh());
    unawaited(refreshPromotionCampaigns().then((_) {
      if (mounted) {
        setState(() {});
        unawaited(_showSignupWelcomeGiftOnce());
      }
    }));
    _restoreAfterResume();
    final outcome = await _resume.run(_reconcileAfterResume);
    if (!mounted || outcome == ResumeOutcome.reconciled) return;
    if (outcome == ResumeOutcome.needsReset) {
      _recoverHome();
    } else {
      _restoreAfterResume();
    }
    if (_resumeRetryScheduled) return;
    _resumeRetryScheduled = true;
    Future<void>.delayed(
        outcome == ResumeOutcome.needsReset
            ? const Duration(seconds: 10)
            : const Duration(seconds: 3), () {
      _resumeRetryScheduled = false;
      if (mounted) unawaited(_onResumed());
    });
  }

  Future<void> _showSignupWelcomeGiftOnce() async {
    Map<String, dynamic>? campaign;
    for (final item in activePromotionCampaigns) {
      if (item['type'] == 'signup_bonus' &&
          item['signup_bonus_credited'] == true &&
          item['signup_bonus_consumed'] != true) {
        campaign = item;
        break;
      }
    }
    if (campaign == null) return;

    final campaignId = campaign['id']?.toString();
    final userId = userDetails['id']?.toString() ??
        userDetails['user_id']?.toString() ??
        'current-user';
    if (campaignId == null || campaignId.isEmpty) return;
    final preferences = await SharedPreferences.getInstance();
    final seenKey = 'taxista_signup_gift_seen_${userId}_$campaignId';
    if (preferences.getBool(seenKey) == true) return;
    await preferences.setBool(seenKey, true);
    if (!mounted) return;

    final reward =
        (campaign['reward_amount'] as num?)?.toStringAsFixed(0) ?? '10';
    final isArabic = languageDirection == 'rtl';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Welcome gift',
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 360),
        pageBuilder: (context, animation, secondaryAnimation) =>
            SignupWelcomeGiftDialog(reward: reward, isArabic: isArabic),
        transitionBuilder: (context, animation, secondaryAnimation, child) =>
            ScaleTransition(
          scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
          child: child,
        ),
      );
    });
  }

  /// Controlled in-app recovery (never a restart): two reconciles in a row
  /// failed, so nothing transient on this page can be trusted. Drop the shared
  /// and ride listeners, clear every flag that puts a layer over the map, and
  /// let the next reconcile rebuild the state once.
  void _recoverHome() {
    if (!mounted) return;
    LiveQueries.instance.reset();
    detachRideStreams();
    _loading = false;
    cancelRequestByUser = false;
    favAddressAdd = false;
    _showLaunchOverlay = false;
    _recoveryOfferTicker?.cancel();
    _recoveryOfferTicker = null;
    positionStream?.cancel();
    positionStream = null;
    _restoreAfterResume();
    valueNotifierHome.incrementNotifier();
  }

  void _onRecurringRides() {
    if (mounted) setState(() {});
  }

  void _onRecurringAnswer() => unawaited(RecurringApi.refresh(force: true));

  void _restoreAfterResume() {
    if (!mounted) return;
    // an answer pressed on the evening reminder while the app was away (another isolate / natively)
    unawaited(RecurringApi.refresh(force: true));
    // A "where to / home / work" tap that was still waiting when the app went
    // away must not keep the Home destination buttons dead.
    _destinationEntry.reset();
    // A loader left over from before the app went away must never sit over a
    // map that is already showing.
    if (_loading == true && state == '3') _loading = false;
    // An "OK" acknowledgement left over from before the app was backgrounded
    // must never keep a full-screen layer over the page.
    if (cancelRequestByUser) cancelRequestByUser = false;
    if (_recoveryOfferTicker == null) startRecoveryOfferTicker();
    if (locationAllowed == true &&
        (positionStream == null || positionStream!.isPaused)) {
      positionStreamData();
    }
    setState(() {});
  }

  Future<void> _reconcileAfterResume() async {
    if (!mounted) return;
    await Future.wait<void>([
      getActiveRiderBookings().then<void>((_) {}, onError: (_) {}),
      fetchPendingRecoveryOfferForRider().then<void>((_) {}, onError: (_) {}),
      refreshScheduledOfferSummary().then<void>((_) {}, onError: (_) {}),
    ]);
    if (!mounted) return;
    await _applyMapStyleIfChanged();
    if (locationAllowed == true &&
        (positionStream == null || positionStream!.isPaused)) {
      positionStreamData();
    }
    if (mounted) setState(() {});
    valueNotifierHome.incrementNotifier();
  }

  /// Loads the map style JSON only when the theme actually changed, instead of
  /// re-reading and re-applying it on every lifecycle event.
  Future<void> _applyMapStyleIfChanged() async {
    final key = isDarkTheme == true
        ? 'assets/dark.json'
        : 'assets/map_style_black.json';
    if (key == _appliedMapStyleKey && _controller != null) return;
    mapStyle = await rootBundle.loadString(key);
    if (!mounted) return;
    _appliedMapStyleKey = key;
    _controller?.setMapStyle(mapStyle);
  }

  void _onPulseIntent() {
    final intent = PulseBookingIntent.pending.value;
    if (intent == null || !mounted || userRequestData.isNotEmpty) return;
    PulseBookingIntent.pending.value = null;
    runDestinationEntryOnce(() => selectFavoriteDestination(intent));
  }

  @override
  void dispose() {
    // A State that stays registered keeps itself (and its map, markers and
    // lists) alive for the life of the app and runs on every lifecycle event.
    RecurringApi.startNew.removeListener(_startRecurringEntry);
    WidgetsBinding.instance.removeObserver(this);
    PulseBookingIntent.pending.removeListener(_onPulseIntent);
    RecurringApi.rides.removeListener(_onRecurringRides);
    ContestsApi.homePost.removeListener(_onRecurringRides);
    PostsApi.homePost.removeListener(_onRecurringRides);
    AmbassadorsApi.homeCard.removeListener(_onRecurringRides);
    RecurringPush.lastAnswer.removeListener(_onRecurringAnswer);
    _pickupSearchController.dispose();
    _homeSheetExpanded.dispose();
    _controller?.dispose();
    _controller = null;
    for (final slide in _carSlides.values) {
      slide.dispose();
    }
    _carSlides.clear();
    unawaited(_mapMarkerSC.close());
    _recoveryOfferTicker?.cancel();
    super.dispose();
  }

  int _bottom = 0;

  GeoHasher geo = GeoHasher();
  double lat = 0.0144927536231884;
  double lon = 0.0181818181818182;
  double lowerLat = 0.0;
  double lowerLon = 0.0;
  double greaterLat = 0.0;
  double greaterLon = 0.0;
  var lower;
  var higher;
  var fdb;
  @override
  Widget build(BuildContext context) => buildMapPage(context);
}
