// ignore_for_file: deprecated_member_use, no_leading_underscores_for_local_identifiers

import '../../functions/money_label.dart';
import '../../jibli/jibli_handoff.dart';
import '../../women/women_ride.dart';
import '../../friend/friend_ride.dart';
import '../../search_rounds/search_rounds.dart';
import '../../women/women_soon.dart';
import '../../trips/destination_change.dart';
import '../../trips/taxi_meter.dart';
import '../../passengers/passengers_ask_card.dart';
import '../../trips/mid_stops.dart';
import '../../trips/open_steps.dart';
import '../../trips/in_trip_wait_pill.dart';
import '../../trips/arrival_ask_card.dart';
import '../../trips/where_now_page.dart';
import '../../trips/instant_not_me.dart';
import '../../functions/route_trim.dart';
import '../../functions/prior_balance.dart';
import '../../widgets/prior_balance_widgets.dart';
import '../../widgets/surcharge_chip.dart';
import '../../passengers/passenger_count.dart';
import '../../functions/nav_eta.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart' as geolocs;
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
// ignore: depend_on_referenced_packages
import 'package:latlong2/latlong.dart' as fmlt;
import 'package:location/location.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart' as perm;
import '../../functions/share_text.dart';
import 'package:taxista/pages/onTripPage/bookingwidgets.dart';
import '../../widgets/call_options.dart';
import '../../functions/market_notice.dart';
import '../../functions/destination_check.dart';
import 'package:vector_math/vector_math.dart' as vector;

import '../../functions/api_guard.dart';
import '../../functions/live_queries.dart';
import '../../functions/next_ride_offer_api.dart';
import '../../functions/offers_v2_api.dart';
import 'booking_confirmation/raise_sent_burst.dart';
import '../../functions/cancel_quote_api.dart';
import '../parcels/errand/errand_ride_card.dart';
import '../parcels/parcel_code_card.dart';
import '../tow/tow_ride_card.dart';
import '../freight/freight_ride_card.dart';
import '../../functions/functions.dart';
import '../../functions/rider_rides.dart';
import '../../functions/booking_send.dart';
import '../../functions/geohash.dart';
import '../../community/favorite_driver_choice.dart';
import '../../growth/gift_widgets.dart';
import '../../supply/far_captains_panel.dart';
import '../../supply/supply_api.dart';
import '../../supply/home_captains.dart' show homeFavorites;
import '../../favorites/favorites_first.dart';
import '../../favorites/favorites_first_card.dart';
import '../../styles/styles.dart';
import '../../translations/translation.dart';
import '../../widgets/widgets.dart';
import '../NavigatorPages/pickcontacts.dart';
import '../NavigatorPages/support.dart';
import '../chatPage/chat_page.dart';
import '../loadingPage/loading.dart';
import '../loadingPage/loadingpage.dart' show LoadingPage;
import '../login/login.dart';
import '../noInternet/noInternet.dart';
import 'choosegoods.dart';
import 'drop_loc_select.dart';
import 'invoice.dart';
import 'map_page.dart';
import 'widgets/booking_status_sheet.dart';
import 'booking_confirmation/widgets/booking_back_button.dart';
import 'booking_confirmation/widgets/trip_support_button.dart';
import 'booking_confirmation/models/ride_pricing_mode.dart';
import '../../growth/daily_gift/agreed_gift_sheet.dart';
import '../../growth/daily_gift/service_gift.dart';
import 'booking_confirmation/widgets/vehicle_service_card.dart';
import 'booking_confirmation/widgets/vehicle_services_section.dart';
import 'booking_confirmation/widgets/service_strip.dart';
import '../../voice_assistant/voice_booking.dart';
import '../../voice_assistant/voice_companion.dart';
import 'widgets/cancellation_sheet.dart';
import 'widgets/location_permission_sheet.dart';
import 'widgets/payment_method_sheet.dart';
import 'widgets/ride_schedule_sheet.dart';
import 'widgets/rider_contact_sheet.dart';
import 'widgets/sos_sheet.dart';
import 'widgets/trip_details_sheet.dart';

import 'booking_confirmation/searching/nearby_driver_selection.dart';
import 'booking_confirmation/searching/search_start_sheet.dart';
import 'booking_confirmation/waiting/request_menu.dart';
import 'booking_confirmation/waiting/waiting_screen.dart';
import 'booking_confirmation/waiting/waiting_search.dart';
import '../../navigation/guarded_navigation.dart';
import '../../functions/calls/admin_call_controller.dart';

import '../pulse/pickup_change_panel.dart';
import '../../functions/pulse_api.dart' show PickupChangeState;
import 'booking_confirmation/widgets/booking_tile.dart';
import '../../games/waiting_games.dart';
import '../../games/ride_host.dart';
import '../../functions/schedule_time.dart';
import '../../trips/next_driver.dart';
import 'package:taxista/widgets/loading.dart';

part 'booking_confirmation/booking_confirmation_controller.dart';
part 'booking_confirmation/booking_confirmation_waiting_turns.dart';
part 'booking_confirmation/booking_confirmation_map_canvas.dart';
part 'booking_confirmation/booking_confirmation_marker_snapshots.dart';
part 'booking_confirmation/booking_confirmation_status_overlays.dart';
part 'booking_confirmation/booking_confirmation_vehicle_services.dart';
part 'booking_confirmation/booking_confirmation_rental_options.dart';
part 'booking_confirmation/booking_confirmation_scheduled_request.dart';
part 'booking_confirmation/booking_confirmation_immediate_request.dart';
part 'booking_confirmation/booking_confirmation_request_handler.dart';
part 'booking_confirmation/rider_fare_offer.dart';
part 'booking_confirmation/booking_confirmation_request_action.dart';
part 'booking_confirmation/booking_confirmation_vehicle_options.dart';
part 'booking_confirmation/booking_confirmation_booking_controls.dart';
part 'booking_confirmation/booking_confirmation_selection_sheet.dart';
part 'booking_confirmation/booking_confirmation_pending_request.dart';
part 'booking_confirmation/search_status_card.dart';
part 'booking_confirmation/booking_confirmation_searching_widgets.dart';
part 'booking_confirmation/booking_confirmation_searching_offer_card.dart';
part 'booking_confirmation/booking_confirmation_searching_driver_sheet.dart';
part 'booking_confirmation/offers_v2_overlay.dart';
part 'booking_confirmation/offers_v2_card.dart';
part 'booking_confirmation/booking_confirmation_fare.dart';
part 'booking_confirmation/booking_confirmation_active_ride.dart';
part 'booking_confirmation/booking_confirmation_map_controls.dart';
part 'booking_confirmation/booking_confirmation_modal_overlays.dart';
part 'booking_confirmation/booking_confirmation_view.dart';
part 'booking_confirmation/booking_confirmation_polyline.dart';

// Taxista brand blue/cyan scheme for the booking confirmation redesign.
// The app's MaterialApp never sets a custom ColorScheme, so
// Theme.of(context).colorScheme.primary anywhere in this app falls back to
// Flutter's default Material 3 purple.
//
// This is a plain function, not a Theme(...) widget, because most of this
// screen's UI (buildVehicleOptions, buildBookingControls, etc.) is built by
// plain mixin methods on _BookingConfirmationState rather than separate
// widget classes - they read `context` via State.context, which is fixed to
// wherever the BookingConfirmation widget itself sits in ITS PARENT's tree.
// A Theme(...) wrapped around this State's own build() output is a
// DESCENDANT of that context, so Theme.of(context) inside those mixin
// methods would still miss it and keep resolving to the ambient (purple)
// app theme. Calling this function directly for `colors` in those methods
// sidesteps that entirely. The separate widget CLASSES under
// booking_confirmation/widgets/ (VehicleServiceCard, VehicleServicesSection)
// don't have this problem - they get their own fresh
// BuildContext at their actual mount position - and still use
// Theme.of(context).colorScheme, picked up correctly via the Theme(...)
// wrapper in _BookingConfirmationState.build() below.
ColorScheme bookingBrandColorScheme() => ColorScheme.fromSeed(
      seedColor: theme,
      brightness: Brightness.light,
    ).copyWith(
      primary: theme,
      onPrimary: Colors.white,
      secondary: themeCyan,
      surface: Colors.white,
      onSurface: textColor,
      onSurfaceVariant: greyText,
      outlineVariant: borderLines,
    );

// ignore: must_be_immutable
class BookingConfirmation extends StatefulWidget {
  dynamic type;

  //type = 1 is rental ride and type = null is regular ride
  BookingConfirmation({super.key, this.type});

  @override
  // a «جيب لي» order has its own screen (it is a ride too)
  // ignore: no_logic_in_create_state
  State<BookingConfirmation> createState() {
    final jibli = JibliRide.orderOf(userRequestData);
    return jibli != null ? JibliHandoff<BookingConfirmation>(jibli) : _BookingConfirmationState();
  }
}

bool serviceNotAvailable = false;
String promoCode = '';
dynamic promoStatus;
dynamic choosenVehicle;
int payingVia = 0;
dynamic timing;

/// «العروض والبحث» v2: the search minute ran out and «مازلت تدوّر؟» is open (its own minute to answer)
bool offersV2Asking = false;
dynamic mapPadding = 0.0;
String goodsSize = '';
bool noDriverFound = false;
// Missed-ride recovery: the backend kept this ride open past the normal
// search window instead of cancelling it (see recovery_active on
// userRequestData). Distinct from noDriverFound - this is "still trying",
// not "gave up".
bool stillSearchingForDriver = false;
Map? pendingRecoveryDriverOffer;
var driverData = {};
var driversData = [];
dynamic choosenDateTime;
bool lowWalletBalance = false;
bool tripReqError = false;
List rentalOption = [];
int rentalChoosenOption = 0;
bool addCoupon = false;
bool isLoading = false;

/// the ride request is on its way to the server: the rider already sees «نبحث لك عن كابتن…», never «الاتصال بطيء»
bool sendingRideRequest = false;
List<fmlt.LatLng> fmpoly = [];
dynamic addLuggagePreferences;
dynamic addPetPreferences;

TextEditingController promoKey = TextEditingController();

class _BookingConfirmationState extends State<BookingConfirmation>
    with
        WidgetsBindingObserver,
        TickerProviderStateMixin,
        _BookingConfirmationController,
        _BookingConfirmationWaitingTurns,
        _BookingConfirmationMapCanvas,
        _BookingConfirmationMarkerSnapshots,
        _BookingConfirmationStatusOverlays,
        _BookingConfirmationVehicleServices,
        _BookingConfirmationRentalOptions,
        _BookingConfirmationScheduledRequest,
        _BookingConfirmationImmediateRequest,
        _BookingConfirmationRequestHandler,
        _BookingConfirmationRequestAction,
        _BookingConfirmationVehicleOptions,
        _BookingConfirmationBookingControls,
        _BookingConfirmationSelectionSheet,
        _BookingConfirmationPendingRequest,
        _BookingConfirmationActiveRide,
        _BookingConfirmationMapControls,
        _BookingConfirmationModalOverlays,
        _BookingConfirmationView {
  // Visual-only redesign scope: the app's MaterialApp never sets a custom
  // ColorScheme, so every Theme.of(context).colorScheme.primary read on
  // this screen (vehicle cards, booking controls, section headers) was
  // silently falling back to Flutter's default Material 3 purple. This
  // screen-local Theme override replaces it with the existing Taxista
  // brand blue (`theme`, styles.dart) so those already-correct widgets
  // render on-brand without touching the app-wide theme in main.dart.
  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(colorScheme: bookingBrandColorScheme()),
      child: AgreedGiftWatcher(child: buildBookingConfirmation(context)),
    );
  }
}

