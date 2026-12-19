// ignore_for_file: no_leading_underscores_for_local_identifiers, unrelated_type_equality_checks

part of '../functions.dart';

Map<String, dynamic> userRequestData = {};

/// the quote of the service chosen on the booking screen; null when there is none
dynamic chosenServiceQuote() =>
    choosenVehicle is int && choosenVehicle >= 0 && choosenVehicle < etaDetails.length ? etaDetails[choosenVehicle] : null;

//create request
String tripError = '';

String _localizedBookingMessage(String? message) {
  final normalized = message?.trim().toLowerCase() ?? '';
  if (normalized == 'no drivers available' ||
      normalized == 'no drivers found' ||
      normalized.contains('no driver available') ||
      normalized.contains('no drivers found')) {
    return languages[choosenLanguage]['text_no_driver_found'];
  }
  if (normalized.isEmpty ||
      normalized.contains('unknown error occurred') ||
      normalized.contains('something went wrong')) {
    return languages[choosenLanguage]['text_something_went_wrong'];
  }
  return message!.trim();
}

String _bookingErrorMessage(String body) {
  try {
    final message = jsonDecode(body)['message']?.toString();
    if (message != null && message.isNotEmpty) {
      return _localizedBookingMessage(message);
    }
  } catch (_) {}
  return languages[choosenLanguage]['text_something_went_wrong'];
}

/// The booking the rider is trying to make right now. Kept after a send whose
/// answer never arrived, so tapping again re-sends the SAME booking and the
/// server hands back the ride it may already have created (never a second).
String? pendingBookingId;

createRequest(value, api) async {
  waitingTime = 0;
  dynamic result;
  debugPrint('drops1 $url$api');
  try {
    // a ride now may name the favourite driver the rider chose ("سواقيني"); the server checks it
    final isRide = api.toString().endsWith('api/v1/request/create');
    pendingBookingId ??= const Uuid().v4();
    final body = isRide
        ? BookingSend.withBookingId(FriendRide.withFriend(WomenRide.withPassenger(withChosenFavorite(value))), pendingBookingId!)
        : value;
    Future<http.Response> post() => http.post(Uri.parse('$url$api'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: body);
    // only the immediate-ride endpoint recognises a repeated booking, so only
    // it is re-sent on its own; the others are sent once, with a time limit
    final response = await BookingSend.send(post, tries: isRide ? BookingSend.attempts : 1);
    if (response == null) {
      internet = false;
      result = 'no internet';
      valueNotifierBook.incrementNotifier();
      return result;
    }
    // the server answered: whatever it said, the next tap is a new booking
    pendingBookingId = null;
    WomenRide.passenger = null;
    if (response.statusCode == 200 && isRide) {
      FriendRide.clear();
    }
    if (response.statusCode == 200) {
      chosenFavoriteDriverId = null;
      chosenFavoriteDriverIds.clear();
      userRequestData = jsonDecode(response.body)['data'];
      streamRequest();
      result = 'success';
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      String? message;
      try {
        message = jsonDecode(response.body)['message']?.toString();
      } catch (_) {
        message = null;
      }
      if (message == 'no drivers available') {
        noDriverFound = true;
      } else {
        tripError = _localizedBookingMessage(message);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    debugPrint('createRequest failed: $e');
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    } else {
      tripError = languages[choosenLanguage]['text_something_went_wrong'];
      tripReqError = true;
      result = 'failure';
    }
    valueNotifierBook.incrementNotifier();
  }
  return result;
}

//create request

createRequestLater(val, api) async {
  dynamic result;
  waitingTime = 0;
  debugPrint('drop $url$api');
  try {
    var response = await http.post(Uri.parse('$url$api'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        // «تاكسيستا نسائي»: who rides, when a man books it for later; «عدد الركاب»: how many
        body: PassengerCount.withCount(WomenRide.withPassenger(val), chosenServiceQuote()));
    WomenRide.passenger = null;
    print("------>response ${response.body}");
    if (response.statusCode == 200) {
      result = 'success';
      userRequestData = jsonDecode(response.body)['data'];
      RepeatChoice.commit(val, userRequestData);
      streamRequest();
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';
      internet = false;
    } else {
      tripError = languages[choosenLanguage]['text_something_went_wrong'];
      tripReqError = true;
      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  }
  return result;
}

//create request with promo code

createRequestLaterPromo() async {
  debugPrint('drop2x ${url}api/v1/request/create');
  dynamic result;
  waitingTime = 0;
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/create'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.latitude,
          'pick_lng':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.longitude,
          'drop_lat':
              addressList.firstWhere((e) => e.id == 'drop').latlng.latitude,
          'drop_lng':
              addressList.firstWhere((e) => e.id == 'drop').latlng.longitude,
          'vehicle_type': etaDetails[choosenVehicle]['zone_type_id'],
          'ride_type': 1,
          'payment_opt': paymentOptForSelection(
              etaDetails[choosenVehicle]['payment_type'], payingVia),
          'pick_address':
              addressList.firstWhere((e) => e.id == 'pickup').address,
          'drop_address': addressList.firstWhere((e) => e.id == 'drop').address,
          'promocode_id': etaDetails[choosenVehicle]['promocode_id'],
          'trip_start_time': choosenDateTime.toString().substring(0, 19),
          'is_later': true,
          'request_eta_amount': etaDetails[choosenVehicle]['total']
        }));
    if (response.statusCode == 200) {
      myMarkers.clear();
      streamRequest();
      valueNotifierBook.incrementNotifier();
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }

  return result;
}

//create rental request

createRentalRequest() async {
  dynamic result;
  debugPrint('drops2 ${url}api/v1/request/create');

  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/create'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.latitude,
          'pick_lng':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.longitude,
          'vehicle_type': rentalOption[choosenVehicle]['zone_type_id'],
          'ride_type': 1,
          'payment_opt': paymentOptForSelection(
              rentalOption[choosenVehicle]['payment_type'], payingVia),
          'pick_address':
              addressList.firstWhere((e) => e.id == 'pickup').address,
          'request_eta_amount': rentalOption[choosenVehicle]['fare_amount'],
          'rental_pack_id': etaDetails[rentalChoosenOption]['id']
        }));
    if (response.statusCode == 200) {
      userRequestData = jsonDecode(response.body)['data'];
      streamRequest();
      result = 'success';

      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
      valueNotifierBook.incrementNotifier();
    }
  }
  return result;
}

RentalRequestWithPromo() async {
  dynamic result;
  debugPrint('drops3x ${url}api/v1/request/create');
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/create'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.latitude,
          'pick_lng':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.longitude,
          'vehicle_type': rentalOption[choosenVehicle]['zone_type_id'],
          'ride_type': 1,
          'payment_opt': paymentOptForSelection(
              rentalOption[choosenVehicle]['payment_type'], payingVia),
          'pick_address':
              addressList.firstWhere((e) => e.id == 'pickup').address,
          'promocode_id': rentalOption[choosenVehicle]['promocode_id'],
          'request_eta_amount': rentalOption[choosenVehicle]['fare_amount'],
          'rental_pack_id': etaDetails[rentalChoosenOption]['id']
        }));
    if (response.statusCode == 200) {
      userRequestData = jsonDecode(response.body)['data'];
      streamRequest();
      result = 'success';
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        debugPrint(response.body);
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

createRentalRequestLater() async {
  dynamic result;
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/create'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.latitude,
          'pick_lng':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.longitude,
          'vehicle_type': rentalOption[choosenVehicle]['zone_type_id'],
          'ride_type': 1,
          'payment_opt': paymentOptForSelection(
              rentalOption[choosenVehicle]['payment_type'], payingVia),
          'pick_address':
              addressList.firstWhere((e) => e.id == 'pickup').address,
          'trip_start_time': choosenDateTime.toString().substring(0, 19),
          'is_later': true,
          'request_eta_amount': rentalOption[choosenVehicle]['fare_amount'],
          'rental_pack_id': etaDetails[rentalChoosenOption]['id']
        }));
    if (response.statusCode == 200) {
      result = 'success';
      streamRequest();
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';
      internet = false;
    }
  }
  return result;
}

createRentalRequestLaterPromo() async {
  dynamic result;
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/create'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.latitude,
          'pick_lng':
              addressList.firstWhere((e) => e.id == 'pickup').latlng.longitude,
          'vehicle_type': rentalOption[choosenVehicle]['zone_type_id'],
          'ride_type': 1,
          'payment_opt': paymentOptForSelection(
              rentalOption[choosenVehicle]['payment_type'], payingVia),
          'pick_address':
              addressList.firstWhere((e) => e.id == 'pickup').address,
          'promocode_id': rentalOption[choosenVehicle]['promocode_id'],
          'trip_start_time': choosenDateTime.toString().substring(0, 19),
          'is_later': true,
          'request_eta_amount': rentalOption[choosenVehicle]['fare_amount'],
          'rental_pack_id': etaDetails[rentalChoosenOption]['id'],
        }));
    if (response.statusCode == 200) {
      myMarkers.clear();
      streamRequest();
      valueNotifierBook.incrementNotifier();
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      if (jsonDecode(response.body)['message'] == 'no drivers available') {
        noDriverFound = true;
      } else {
        debugPrint(response.body);
        tripError = _bookingErrorMessage(response.body);
        tripReqError = true;
      }

      result = 'failure';
      valueNotifierBook.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }

  return result;
}

List<RequestCreate> createRequestList = <RequestCreate>[];

class RequestCreate {
  dynamic pickLat;
  dynamic pickLng;
  dynamic dropLat;
  dynamic dropLng;
  dynamic vehicleType;
  dynamic rideType;
  dynamic paymentOpt;
  dynamic pickAddress;
  dynamic dropAddress;
  dynamic promoCodeId;

  RequestCreate(
      {this.pickLat,
      this.pickLng,
      this.dropLat,
      this.dropLng,
      this.vehicleType,
      this.rideType,
      this.paymentOpt,
      this.pickAddress,
      this.dropAddress,
      this.promoCodeId});

  Map<String, dynamic> toJson() => {
        'pick_lat': pickLat,
        'pick_lng': pickLng,
        'drop_lat': dropLat,
        'drop_lng': dropLng,
        'vehicle_type': vehicleType,
        'ride_type': rideType,
        'payment_opt': paymentOpt,
        'pick_address': pickAddress,
        'drop_address': dropAddress,
        'promocode_id': promoCodeId
      };
}

//user cancel request

// One cancel at a time. A second tap (or the search timer firing while the
// rider is already cancelling) joins the request in flight instead of sending
// another; the backend is idempotent too, so a retry after a timeout is safe.
final SingleFlight<dynamic> _cancelFlight = SingleFlight<dynamic>();

/// POST /request/cancel with a timeout and, for a 429, exactly one retry after
/// the server's Retry-After (when it is short). Never loops.
Future<http.Response> _postCancel(Map<String, dynamic> body) async {
  Future<http.Response> send() => http
      .post(Uri.parse('${url}api/v1/request/cancel'),
          headers: {
            'Authorization': 'Bearer ${bearerToken[0].token}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body))
      .timeout(const Duration(seconds: 15));
  var response = await send();
  if (response.statusCode == 429) {
    final wait = retryAfterOf(response.headers) ?? const Duration(seconds: 2);
    if (wait <= const Duration(seconds: 8)) {
      await Future<void>.delayed(wait);
      response = await send();
    }
  }
  return response;
}

Future<dynamic> cancelRequest() => _cancelFlight.run(_cancelRequest);

Future<dynamic> _cancelRequest() async {
  dynamic result;
  try {
    final response = await _postCancel({'request_id': userRequestData['id']});
    debugPrint('cancel ${response.statusCode}');

    // 200 = cancelled; 410 = the ride is already gone (cancelled elsewhere or
    // finished) - either way the search is over for this rider.
    final answer = rideAnswerOf(response.statusCode, response.body);
    if (answer == RideAnswer.ok || answer == RideAnswer.gone) {
      userCancelled = true;
      if (userRequestData['is_bid_ride'] == 1) {
        FirebaseDatabase.instance
            .ref('bid-meta/${userRequestData["id"]}')
            .remove();
      }
      userRequestData = {};
      if (requestStreamStart?.isPaused == false ||
          requestStreamEnd?.isPaused == false) {
        requestStreamStart?.cancel();
        requestStreamEnd?.cancel();
        requestStreamStart = null;
        requestStreamEnd = null;
      }
      result = 'success';
      valueNotifierBook.incrementNotifier();
    } else if (answer == RideAnswer.unauthorized) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = answer == RideAnswer.throttled ? 'throttled' : 'failed';
    }
  } on SocketException {
    internet = false;
  } on TimeoutException {
    result = 'failed';
  } catch (_) {
    result = 'failed';
  }
  return result;
}

cancelLaterRequest(val) async {
  dynamic result;
  debugPrint('drops2 ${url}api/v1/request/cancel');
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/cancel'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'request_id': val}));
    debugPrint('drops2 ${response.statusCode}');

    if (response.statusCode == 200) {
      userRequestData = {};
      if (requestStreamStart?.isPaused == false ||
          requestStreamEnd?.isPaused == false) {
        requestStreamStart?.cancel();
        requestStreamEnd?.cancel();
        requestStreamStart = null;
        requestStreamEnd = null;
      }
      result = 'success';
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      result = 'failed';
      debugPrint(response.body);
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}

//user cancel request with reason

Future<dynamic> cancelRequestWithReason(reason) =>
    _cancelFlight.run(() => _cancelRequestWithReason(reason));

/// «تعويض الكابتن»: the rider's answer to the cancel quote (null = no quote was shown)
bool? pendingCancelCompensate;

Future<dynamic> _cancelRequestWithReason(reason) async {
  dynamic result;
  try {
    final compensate = pendingCancelCompensate;
    final response = await _postCancel({
      'request_id': userRequestData['id'],
      'reason': reason,
      if (compensate != null) 'compensate': compensate ? 1 : 0,
    });
    pendingCancelCompensate = null;
    debugPrint('cancel(reason) ${response.statusCode}');

    final answer = rideAnswerOf(response.statusCode, response.body);
    if (answer == RideAnswer.ok || answer == RideAnswer.gone) {
      cancelRequestByUser = true;
      userRequestData = {};
      if (rideStreamUpdate?.isPaused == false ||
          rideStreamStart?.isPaused == false) {
        rideStreamUpdate?.cancel();
        rideStreamUpdate = null;
        rideStreamStart?.cancel();
        rideStreamStart = null;
      }
      await getUserDetails();
      result = 'success';
      valueNotifierBook.incrementNotifier();
    } else if (answer == RideAnswer.unauthorized) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = answer == RideAnswer.throttled ? 'throttled' : 'failed';
    }
  } on SocketException {
    internet = false;
  } on TimeoutException {
    result = 'failed';
  } catch (_) {
    result = 'failed';
  }
  return result;
}

//making call to user

makingPhoneCall(phnumber) async {
  var mobileCall = 'tel:$phnumber';
  // ignore: deprecated_member_use
  if (await canLaunch(mobileCall)) {
    // ignore: deprecated_member_use
    await launch(mobileCall);
  } else {
    throw 'Could not launch $mobileCall';
  }
}

//cancellation reason
List cancelReasonsList = [];
cancelReason(reason) async {
  dynamic result;
  try {
    var response = await http.get(
      Uri.parse(
          '${url}api/v1/common/cancallation/reasons?arrived=$reason&transport_type=${userRequestData['transport_type']}'),
      headers: {
        'Authorization': 'Bearer ${bearerToken[0].token}',
        'Content-Type': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      cancelReasonsList = jsonDecode(response.body)['data'];
      result = true;
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = false;
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

/// Pre-accept counterpart to cancelReason() above - the ride is still
/// searching, no driver assigned yet, so the existing arrival_status axis
/// (before/after the driver ARRIVES at pickup, which presupposes one
/// already exists) doesn't apply. The backend filters by
/// available_before_accept instead (?stage=pre_accept), admin-configured
/// per reason - never a hardcoded list here.
fetchPreAcceptCancelReasons() async {
  dynamic result;
  try {
    var response = await http.get(
      Uri.parse(
          '${url}api/v1/common/cancallation/reasons?stage=pre_accept&transport_type=${userRequestData['transport_type']}'),
      headers: {
        'Authorization': 'Bearer ${bearerToken[0].token}',
        'Content-Type': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      cancelReasonsList = jsonDecode(response.body)['data'];
      result = true;
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = false;
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

List<CancelReasonJson> cancelJson = <CancelReasonJson>[];

class CancelReasonJson {
  dynamic requestId;
  dynamic reason;

  CancelReasonJson({this.requestId, this.reason});

  Map<String, dynamic> toJson() {
    return {'request_id': requestId, 'reason': reason};
  }
}

//add user rating

userRating() async {
  dynamic result;
  final ratedId = '${userRequestData['id'] ?? ''}';
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/rating'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({
          'request_id': userRequestData['id'],
          'rating': review,
          'comment': feedback
        }));
    if (response.statusCode == 200) {
      unawaited(LiveActivity.endRide(ratedId)); // its lock-screen card leaves too
      ismulitipleride = false;
      await getUserDetails();
      result = true;
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = false;
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//class for realtime database driver data

class NearByDriver {
  double bearing;
  String g;
  String id;
  List l;
  String updatedAt;

  NearByDriver(
      {required this.bearing,
      required this.g,
      required this.id,
      required this.l,
      required this.updatedAt});

  factory NearByDriver.fromJson(Map<String, dynamic> json) {
    return NearByDriver(
        id: json['id'],
        bearing: json['bearing'],
        g: json['g'],
        l: json['l'],
        updatedAt: json['updated_at']);
  }
}

//add favourites location

addFavLocation(lat, lng, add, name) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/user/add-favourite-location'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({
          'pick_lat': lat,
          'pick_lng': lng,
          'pick_address': add,
          'address_name': name
        }));
    if (response.statusCode == 200) {
      result = true;
      await getUserDetails();
      valueNotifierHome.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = false;
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}

//sos data
List sosData = [];
