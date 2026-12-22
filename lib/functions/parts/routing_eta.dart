// ignore_for_file: no_leading_underscores_for_local_identifiers, unrelated_type_equality_checks

part of '../functions.dart';

Future<List> getPolylines(plat, plng, dlat, dlng) async {
  final requestGeneration = ++_polylineRequestGeneration;
  final routePoints = <LatLng>[];
  final Box cacheBox = Hive.box('geocoding_cache');

  String pickLat = '';
  String pickLng = '';
  String dropLat = '';
  String dropLng = '';

  if (plat == '' && dlat == '') {
    // a ride with «وقفة في النص» stops: the booked route (poly_line) does not pass through them
    if (userRequestData.isEmpty ||
        userRequestData['poly_line'] == null ||
        userRequestData['poly_line'] == '' ||
        MidStops.of(userRequestData).isNotEmpty) {
      for (var i = 1; i < addressList.length; i++) {
        pickLat = addressList[i - 1].latlng.latitude.toString();
        pickLng = addressList[i - 1].latlng.longitude.toString();
        dropLat = addressList[i].latlng.latitude.toString();
        dropLng = addressList[i].latlng.longitude.toString();

        String cacheKey = 'polyline_${pickLat}_$pickLng|${dropLat}_$dropLng';

        if (cacheBox.containsKey(cacheKey)) {
          polyString = cacheBox.get(cacheKey);
          _appendRouteSegment(routePoints, decodePolylinePoints(polyString));
          continue;
        }

        try {
          http.Response value;

          Uri url = Uri.parse(
              'https://maps.googleapis.com/maps/api/directions/json?origin=$pickLat%2C$pickLng&destination=$dropLat%2C$dropLng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey');

          Map<String, String> headers = Platform.isAndroid
              ? {
                  'X-Android-Package': packageName,
                  'X-Android-Cert': signKey,
                }
              : {
                  'X-IOS-Bundle-Identifier': packageName,
                };

          value = await http.get(url, headers: headers);

          if (value.statusCode == 200) {
            var steps = jsonDecode(value.body)['routes'][0]['overview_polyline']
                ['points'];

            if (i == 1) {
              polyString = steps;
            } else {
              polyString = '${polyString}poly$steps';
            }

            _appendRouteSegment(routePoints, decodePolylinePoints(steps));
            cacheBox.put(cacheKey, steps);
          }
        } catch (e) {
          if (e is SocketException) {
            internet = false;
          }
        }
      }
    } else {
      List poly = userRequestData['poly_line'].toString().split('poly');
      for (var i = 0; i < poly.length; i++) {
        _appendRouteSegment(routePoints, decodePolylinePoints(poly[i]));
      }
    }
  } else {
    String cacheKey = 'polyline_${plat}_$plng|${dlat}_$dlng';

    if (cacheBox.containsKey(cacheKey)) {
      polyString = cacheBox.get(cacheKey);
      _appendRouteSegment(routePoints, decodePolylinePoints(polyString));
    } else {
      try {
        http.Response value;

        Uri url = Uri.parse(
            'https://maps.googleapis.com/maps/api/directions/json?origin=$plat%2C$plng&destination=$dlat%2C$dlng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey');

        Map<String, String> headers = Platform.isAndroid
            ? {
                'X-Android-Package': packageName,
                'X-Android-Cert': signKey,
              }
            : {
                'X-IOS-Bundle-Identifier': packageName,
              };

        value = await http.get(url, headers: headers);

        if (value.statusCode == 200) {
          var steps = jsonDecode(value.body)['routes'][0]['overview_polyline']
              ['points'];

          polyString = steps;
          _appendRouteSegment(routePoints, decodePolylinePoints(steps));

          cacheBox.put(cacheKey, steps);
        }
      } catch (e) {
        if (e is SocketException) {
          internet = false;
        }
      }
    }
  }

  // Route requests can overlap during rebuilds and driver updates. Only the
  // newest complete response is allowed to paint the map; otherwise points
  // from two responses get joined by an incorrect straight line.
  if (requestGeneration == _polylineRequestGeneration) {
    await _paintRouteProgressively(routePoints, requestGeneration);
  }

  polyGot = false;
  return polyList;
}

// getPolylines(plat, plng, dlat, dlng) async {
//   polyList.clear();
//   String pickLat = '';
//   String pickLng = '';
//   String dropLat = '';

//   String dropLng = '';
//   if (plat == '' && dlat == '') {
//     if (userRequestData.isEmpty ||
//         userRequestData['poly_line'] == null ||
//         userRequestData['poly_line'] == '') {
//       for (var i = 1; i < addressList.length; i++) {
//         pickLat = addressList[i - 1].latlng.latitude.toString();
//         pickLng = addressList[i - 1].latlng.longitude.toString();
//         dropLat = addressList[i].latlng.latitude.toString();
//         dropLng = addressList[i].latlng.longitude.toString();
//         try {
//           http.Response value;

//           if (Platform.isIOS) {
//             value = await http.get(
//                 Uri.parse(
//                     'https://maps.googleapis.com/maps/api/directions/json?origin=$pickLat%2C$pickLng&destination=$dropLat%2C$dropLng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey'),
//                 headers: {
//                   'X-Android-Package': packageName,
//                   'X-Android-Cert': signKey
//                 });
//           } else {
//             value = await http.get(
//                 Uri.parse(
//                     'https://maps.googleapis.com/maps/api/directions/json?origin=$pickLat%2C$pickLng&destination=$dropLat%2C$dropLng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey'),
//                 headers: {'X-IOS-Bundle-Identifier': packageName});
//           }

//           if (value.statusCode == 200) {
//             debugPrint('stepsoto ${value.body}');
//             var steps = jsonDecode(value.body)['routes'][0]['overview_polyline']
//                 ['points'];
//             debugPrint('stepsoto $steps');
//             if (i == 1) {
//               polyString = steps;
//             } else {
//               polyString = '${polyString}poly$steps';
//             }
//             decodeEncodedPolyline(steps);
//           } else {}
//         } catch (e) {
//           if (e is SocketException) {
//             internet = false;
//           }
//         }
//       }
//     } else {
//       List poly = userRequestData['poly_line'].toString().split('poly');
//       for (var i = 0; i < poly.length; i++) {
//         decodeEncodedPolyline(poly[i]);
//       }
//     }
//   } else {
//     try {
//       http.Response value;

//       if (Platform.isAndroid) {
//         value = await http.get(
//             Uri.parse(
//                 'https://maps.googleapis.com/maps/api/directions/json?origin=$plat%2C$plng&destination=$dlat%2C$dlng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey'),
//             headers: {
//               'X-Android-Package': packageName,
//               'X-Android-Cert': signKey
//             });
//       } else {
//         value = await http.get(
//             Uri.parse(
//                 'https://maps.googleapis.com/maps/api/directions/json?origin=$plat%2C$plng&destination=$dlat%2C$dlng&avoid=ferries|indoor&alternatives=true&mode=driving&key=$mapkey'),
//             headers: {'X-IOS-Bundle-Identifier': packageName});
//       }
//       if (value.statusCode == 200) {
//         var steps =
//             jsonDecode(value.body)['routes'][0]['overview_polyline']['points'];

//         // debugPrintWrapped(steps.toString());
//         polyString = steps;
//         decodeEncodedPolyline(steps);
//       } else {}
//     } catch (e) {
//       if (e is SocketException) {
//         internet = false;
//       }
//     }
//   }
//   polyGot = false;
//   return polyList;
// }

class RouteInfo {
  final int distance;
  final String summary;
  final List steps;

  RouteInfo({
    required this.distance,
    required this.summary,
    required this.steps,
  });
}

//polyline decode

Set<Polyline> polyline = {};

List<LatLng> decodePolylinePoints(String encoded) {
  final points = <LatLng>[];
  int index = 0, len = encoded.length;
  int lat = 0, lng = 0;

  while (index < len) {
    int b, shift = 0, result = 0;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
    lat += dlat;

    shift = 0;
    result = 0;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
    lng += dlng;
    points.add(LatLng((lat / 1E5).toDouble(), (lng / 1E5).toDouble()));
  }

  return points;
}

void _appendRouteSegment(List<LatLng> route, List<LatLng> segment) {
  if (segment.isEmpty) return;
  final startsAtPreviousPoint = route.isNotEmpty && route.last == segment.first;
  route.addAll(startsAtPreviousPoint ? segment.skip(1) : segment);
}

Future<void> _paintRouteProgressively(
    List<LatLng> route, int requestGeneration) async {
  polyList = List<LatLng>.from(route);
  if (route.length < 2) {
    polyline.clear();
    valueNotifierBook.incrementNotifier();
    return;
  }

  const frameCount = 24;
  for (var frame = 1; frame <= frameCount; frame++) {
    if (requestGeneration != _polylineRequestGeneration) return;
    final visibleCount = ((route.length * frame) / frameCount)
        .ceil()
        .clamp(2, route.length)
        .toInt();
    polyline = {
      Polyline(
        polylineId: const PolylineId('active_route'),
        color: const Color(0xFF1677FF),
        visible: true,
        width: 5,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        points: route.take(visibleCount).toList(growable: false),
      ),
    };
    valueNotifierBook.incrementNotifier();
    if (frame != frameCount) {
      await Future<void>.delayed(const Duration(milliseconds: 28));
    }
  }
}

List<PointLatLng> decodeEncodedPolyline(String encoded) {
  final points = decodePolylinePoints(encoded);
  polyList = List<LatLng>.from(points);

  polyline = {
    Polyline(
      polylineId: const PolylineId('active_route'),
      color: const Color(0xFF1677FF),
      visible: true,
      width: 5,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
      points: polyList,
    ),
  };

  valueNotifierBook.incrementNotifier();
  return points
      .map((point) => PointLatLng(point.latitude, point.longitude))
      .toList(growable: false);
}

class PointLatLng {
  /// Creates a geographical location specified in degrees [latitude] and
  /// [longitude].
  ///
  const PointLatLng(double latitude, double longitude)
      // ignore: unnecessary_null_comparison
      : assert(latitude != null),
        // ignore: unnecessary_null_comparison
        assert(longitude != null),
        // ignore: unnecessary_this, prefer_initializing_formals
        this.latitude = latitude,
        // ignore: unnecessary_this, prefer_initializing_formals
        this.longitude = longitude;

  /// The latitude in degrees.
  final double latitude;

  /// The longitude in degrees
  final double longitude;

  @override
  String toString() {
    return "lat: $latitude / longitude: $longitude";
  }
}

//get goods list
List goodsTypeList = [];

getGoodsList() async {
  dynamic result;
  goodsTypeList.clear();
  try {
    var response = await http.get(Uri.parse('${url}api/v1/common/goods-types'));
    if (response.statusCode == 200) {
      goodsTypeList = jsonDecode(response.body)['data'];
      valueNotifierBook.incrementNotifier();
      result = 'success';
    } else {
      debugPrint(response.body);
      result = 'false';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//drop stops list
List<DropStops> dropStopList = <DropStops>[];

class DropStops {
  String order;
  double latitude;
  double longitude;
  String? pocName;
  String? pocNumber;
  dynamic pocInstruction;
  String address;

  DropStops(
      {required this.order,
      required this.latitude,
      required this.longitude,
      this.pocName,
      this.pocNumber,
      this.pocInstruction,
      required this.address});

  Map<String, dynamic> toJson() => {
        'order': order,
        'latitude': latitude,
        'longitude': longitude,
        'poc_name': pocName,
        'poc_mobile': pocNumber,
        'poc_instruction': pocInstruction,
        'address': address,
      };
}

List etaDetails = [];

//eta request

bool shouldSendStopsForEta(int addressCount, int stopCount) =>
    addressCount > 2 && stopCount > 0;

/// «الزيادات (الليل والطقس)»: once «لاحقًا» has a time, the quote is asked for that moment (the night hours of
/// then, not of now), so the price on the card is the one booked. Nothing for «توا» or a time already past;
/// an older server ignores it.
Map<String, dynamic> etaPickupTime() {
  final at = etaLaterPickup();
  if (at == null || !at.isAfter(DateTime.now())) return const {};
  return {'trip_start_time': at.toString().substring(0, 19)};
}

/// The coupon in force on the prices shown (typed and accepted: the field keeps it until «إزالة»), so asking the
/// prices again for a new time or a new passenger count keeps its discount.
String? etaAppliedPromo() {
  if (promoCode.toString().isNotEmpty && addCoupon) return promoCode.toString();
  final typed = promoKey.text.trim();
  return promoStatus == 1 && typed.isNotEmpty ? typed : null;
}

/// «عدد الركاب»: the count he chose, so each service answers with the price for it. Nothing for one passenger
/// or a delivery; an older server ignores it.
Map<String, dynamic> etaPassengers() => choosenTransportType == 0 ? PassengerCount.etaInput() : const {};

/// the «لاحقًا» time the booking screens chose (they own that choice and wire this up); null = now
DateTime? Function() etaLaterPickup = () => null;

/// After «لاحقًا» picks a time (or goes back to «توا»): the same services priced again for that moment, in place,
/// so the chosen one stays chosen. Quiet on any failure (the old prices stay, the server prices the booking).
Future<void> refreshEtaPrices() async {
  if (etaDetails.isEmpty || addressList.where((e) => e.type == 'drop').isEmpty) return;
  try {
    final pick = addressList.firstWhere((e) => e.type == 'pickup').latlng;
    final drop = addressList.lastWhere((e) => e.type == 'drop').latlng;
    final response = await http
        .post(Uri.parse('${url}api/v1/request/eta'),
            headers: {'Authorization': 'Bearer ${bearerToken[0].token}', 'Content-Type': 'application/json'},
            body: jsonEncode({
              'pick_lat': pick.latitude,
              'pick_lng': pick.longitude,
              'drop_lat': drop.latitude,
              'drop_lng': drop.longitude,
              if (shouldSendStopsForEta(addressList.length, dropStopList.length)) 'stops': jsonEncode(dropStopList),
              'ride_type': 1,
              'women_passenger_supported': 1,
              'coming_soon_supported': 1,
              'transport_type': (choosenTransportType == 0) ? 'taxi' : 'delivery',
              if (etaAppliedPromo() case final promo?) 'promo_code': promo,
              ...etaPickupTime(),
              ...etaPassengers(),
            }))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return;
    final fresh = jsonDecode(response.body)['data'];
    if (fresh is! List) return;
    var changed = false;
    for (var i = 0; i < etaDetails.length; i++) {
      final id = '${etaDetails[i]['zone_type_id']}';
      for (final row in fresh) {
        if (row is Map && '${row['zone_type_id']}' == id) {
          etaDetails[i] = row;
          changed = true;
          break;
        }
      }
    }
    if (changed) valueNotifierBook.incrementNotifier();
  } catch (e) {
    debugPrint('ETA refresh failed: $e');
  }
}

/// «تاكسيستا اقتصادي»: the first fixed-price taxi service whose name says economy (never a «قريبًا» one,
/// never «مفاوضة»/bidding); -1 when the quote has none
int economyServiceIndex(List services) {
  for (var i = 0; i < services.length; i++) {
    final s = services[i];
    if (s is! Map) continue;
    if (WomenRide.isSoon(s)) continue;
    final name = '${s['name'] ?? s['service_name'] ?? ''}'.trim().toLowerCase();
    final economy = name.contains('اقتصادي') || name.contains('economy') || name.contains('economic');
    if (!economy || name.contains('مفاوض')) continue;
    if (RidePricingMode.fromService(s) == RidePricingMode.riderOffer) continue;
    return i;
  }
  return -1;
}

/// The services of a quote become the screen's: the default one chosen (never a «قريبًا» service), or the one
/// he said to «احكي مع تاكسيستا» a moment ago. True when there is one to book.
bool takeEtaDetails(List data) {
  etaDetails = data;
  if (etaDetails.isEmpty) return false;
  // «تاكسيستا اقتصادي» (fixed price) is the first choice, not «تاكسيستا مفاوضة» (owner 2026-12-22);
  // without it the server's is_default, else the first service
  final economy = economyServiceIndex(etaDetails);
  choosenVehicle = WomenRide.firstBookable(
      etaDetails,
      economy >= 0
          ? economy
          : (etaDetails.where((element) => element['is_default'] == true).isNotEmpty)
              ? etaDetails.indexWhere((element) => element['is_default'] == true)
              : 0);
  choosenVehicle = VoiceBooking.pick(etaDetails, choosenVehicle);
  valueNotifierBook.incrementNotifier();
  valueNotifierHome.incrementNotifier();
  return true;
}

/// a quote that does not come is an error the rider can retry, never a screen that waits for ever
const etaTimeout = Duration(seconds: 20);

etaRequest({transport, outstation}) async {
  etaDetails.clear();
  dynamic result;
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/eta'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: (addressList
                    .where((element) => element.type == 'drop')
                    .isNotEmpty &&
                !shouldSendStopsForEta(addressList.length, dropStopList.length))
            ? jsonEncode({
                'pick_lat': addressList
                    .firstWhere((e) => e.type == 'pickup')
                    .latlng
                    .latitude,
                'pick_lng': addressList
                    .firstWhere((e) => e.type == 'pickup')
                    .latlng
                    .longitude,
                'drop_lat': addressList
                    .lastWhere((e) => e.type == 'drop')
                    .latlng
                    .latitude,
                'drop_lng': addressList
                    .lastWhere((e) => e.type == 'drop')
                    .latlng
                    .longitude,
                'ride_type': 1,
                // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                'women_passenger_supported': 1,
                'coming_soon_supported': 1,
                'transport_type': (transport == null)
                    ? (choosenTransportType == 0)
                        ? 'taxi'
                        : 'delivery'
                    : transport,
                'is_outstation': outstation,
                ...etaPickupTime(),
                ...etaPassengers(),
              })
            : (shouldSendStopsForEta(addressList.length, dropStopList.length) &&
                    addressList
                        .where((element) => element.type == 'drop')
                        .isNotEmpty)
                ? jsonEncode({
                    'pick_lat': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .latitude,
                    'pick_lng': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .longitude,
                    'drop_lat': addressList
                        .lastWhere((e) => e.type == 'drop')
                        .latlng
                        .latitude,
                    'drop_lng': addressList
                        .lastWhere((e) => e.type == 'drop')
                        .latlng
                        .longitude,
                    'stops': jsonEncode(dropStopList),
                    'ride_type': 1,
                    // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                    'women_passenger_supported': 1,
                    'coming_soon_supported': 1,
                    'transport_type':
                        (choosenTransportType == 0) ? 'taxi' : 'delivery',
                    'is_outstation': outstation,
                    ...etaPickupTime(),
                    ...etaPassengers(),
                  })
                : jsonEncode({
                    'pick_lat': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .latitude,
                    'pick_lng': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .longitude,
                    'ride_type': 1,
                    // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                    'women_passenger_supported': 1,
                    'coming_soon_supported': 1,
                    'transport_type':
                        (choosenTransportType == 0) ? 'taxi' : 'delivery',
                    'is_outstation': outstation,
                    ...etaPickupTime(),
                    ...etaPassengers(),
                  })).timeout(etaTimeout);

    if (response.statusCode == 200) {
      if (!takeEtaDetails(jsonDecode(response.body)['data'])) {
        serviceNotAvailable = true;
        debugPrint(
            'ETA returned no active vehicle types for the selected zone.');
        valueNotifierBook.incrementNotifier();
        valueNotifierHome.incrementNotifier();
        return false;
      }
      result = true;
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
      if (message == "service not available with this location") {
        serviceNotAvailable = true;
      } else {
        tripError = (message == null || message.isEmpty)
            ? languages[choosenLanguage]['text_something_went_wrong']
            : message;
        tripReqError = true;
      }
      result = false;
    }
    return result;
  } catch (e) {
    debugPrint('ETA request failed: $e');
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    } else {
      tripError = languages[choosenLanguage]['text_something_went_wrong'];
      tripReqError = true;
      result = false;
    }
    return result;
  }
}

etaRequestWithPromo({outstation}) async {
  dynamic result;
  final selectedZoneTypeId = choosenVehicle != null && etaDetails.isNotEmpty
      ? etaDetails[choosenVehicle]['zone_type_id']
      : null;
  if (choosenVehicle != null &&
      etaDetails.isNotEmpty &&
      etaDetails[choosenVehicle]['coupon_supported'] == false) {
    promoStatus = 2;
    couponerror = true;
    valueNotifierBook.incrementNotifier();
    return false;
  }
  try {
    var response = await http.post(Uri.parse('${url}api/v1/request/eta'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: (addressList
                    .where((element) => element.type == 'drop')
                    .isNotEmpty &&
                !shouldSendStopsForEta(addressList.length, dropStopList.length))
            ? jsonEncode({
                'pick_lat': addressList
                    .firstWhere((e) => e.type == 'pickup')
                    .latlng
                    .latitude,
                'pick_lng': addressList
                    .firstWhere((e) => e.type == 'pickup')
                    .latlng
                    .longitude,
                'drop_lat': addressList
                    .lastWhere((e) => e.type == 'drop')
                    .latlng
                    .latitude,
                'drop_lng': addressList
                    .lastWhere((e) => e.type == 'drop')
                    .latlng
                    .longitude,
                'ride_type': 1,
                // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                'women_passenger_supported': 1,
                'coming_soon_supported': 1,
                'promo_code': promoCode,
                'transport_type':
                    (choosenTransportType == 0) ? 'taxi' : 'delivery',
                'is_outstation': outstation,
                ...etaPickupTime(),
                ...etaPassengers(),
              })
            : (shouldSendStopsForEta(addressList.length, dropStopList.length) &&
                    addressList
                        .where((element) => element.type == 'drop')
                        .isNotEmpty)
                ? jsonEncode({
                    'pick_lat': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .latitude,
                    'pick_lng': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .longitude,
                    'drop_lat': addressList
                        .lastWhere((e) => e.type == 'drop')
                        .latlng
                        .latitude,
                    'drop_lng': addressList
                        .lastWhere((e) => e.type == 'drop')
                        .latlng
                        .longitude,
                    'stops': jsonEncode(dropStopList),
                    'ride_type': 1,
                    // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                    'women_passenger_supported': 1,
                    'coming_soon_supported': 1,
                    'promo_code': promoCode,
                    'transport_type':
                        (choosenTransportType == 0) ? 'taxi' : 'delivery',
                    'is_outstation': outstation,
                    ...etaPickupTime(),
                    ...etaPassengers(),
                  })
                : jsonEncode({
                    'pick_lat': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .latitude,
                    'pick_lng': addressList
                        .firstWhere((e) => e.type == 'pickup')
                        .latlng
                        .longitude,
                    'ride_type': 1,
                    // «تاكسيستا نسائي»: this app asks a man who rides, so the server may list the women services
                    'women_passenger_supported': 1,
                    'coming_soon_supported': 1,
                    'promo_code': promoCode,
                    'transport_type':
                        (choosenTransportType == 0) ? 'taxi' : 'delivery',
                    'is_outstation': outstation,
                    ...etaPickupTime(),
                    ...etaPassengers(),
                  }));

    if (response.statusCode == 200) {
      etaDetails = jsonDecode(response.body)['data'];
      if (selectedZoneTypeId != null) {
        final selectedIndex = etaDetails.indexWhere(
            (service) => service['zone_type_id'] == selectedZoneTypeId);
        if (selectedIndex >= 0) choosenVehicle = selectedIndex;
      }
      promoCode = '';
      promoStatus = 1;
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      promoStatus = 2;
      // promoCode = '';
      couponerror = true;
      valueNotifierBook.incrementNotifier();

      result = false;
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}

//rental eta request

rentalEta() async {
  dynamic result;
  try {
    var response =
        await http.post(Uri.parse('${url}api/v1/request/list-packages'),
            headers: {
              'Authorization': 'Bearer ${bearerToken[0].token}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'pick_lat': (userRequestData.isNotEmpty)
                  ? userRequestData['pick_lat']
                  : addressList
                      .firstWhere((e) => e.type == 'pickup')
                      .latlng
                      .latitude,
              'pick_lng': (userRequestData.isNotEmpty)
                  ? userRequestData['pick_lng']
                  : addressList
                      .firstWhere((e) => e.type == 'pickup')
                      .latlng
                      .longitude,
              'transport_type':
                  (choosenTransportType == 0) ? 'taxi' : 'delivery'
            }));

    if (response.statusCode == 200) {
      etaDetails = jsonDecode(response.body)['data'];
      rentalOption = etaDetails[0]['typesWithPrice']['data'];
      rentalChoosenOption = 0;
      choosenVehicle = 0;
      result = true;
      valueNotifierBook.incrementNotifier();
      // debugPrintWrapped('rental eta ' + response.body);
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      result = false;
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}

bool couponerror = false;
rentalRequestWithPromo() async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/request/list-packages'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'pick_lat':
              addressList.firstWhere((e) => e.type == 'pickup').latlng.latitude,
          'pick_lng': addressList
              .firstWhere((e) => e.type == 'pickup')
              .latlng
              .longitude,
          'ride_type': 1,
          'promo_code': promoCode,
          'transport_type': (choosenTransportType == 0) ? 'taxi' : 'delivery'
        }));

    if (response.statusCode == 200) {
      etaDetails = jsonDecode(response.body)['data'];
      rentalOption = etaDetails[0]['typesWithPrice']['data'];
      rentalChoosenOption = 0;
      promoCode = '';
      promoStatus = 1;
      valueNotifierBook.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      promoStatus = 2;
      couponerror = true;
      // promoCode = '';
      valueNotifierBook.incrementNotifier();

      result = false;
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}

//calculate distance

calculateDistance(lat1, lon1, lat2, lon2) {
  var p = 0.017453292519943295;
  var a = 0.5 -
      cos((lat2 - lat1) * p) / 2 +
      cos(lat1 * p) * cos(lat2 * p) * (1 - cos((lon2 - lon1) * p)) / 2;
  var val = (12742 * asin(sqrt(a))) * 1000;
  return val;
}
