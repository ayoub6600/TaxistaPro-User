// ignore_for_file: no_leading_underscores_for_local_identifiers, unrelated_type_equality_checks

part of '../functions.dart';

payMoneyStripe(nonce) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/stripe/make-payment-for-ride'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode(
            {'request_id': userRequestData['id'], 'payment_id': nonce}));
    if (response.statusCode == 200) {
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//paystack payment
Map<String, dynamic> paystackCode = {};

getPaystackPayment(body) async {
  dynamic results;
  paystackCode.clear();
  try {
    var response =
        await http.post(Uri.parse('${url}api/v1/payment/paystack/initialize'),
            headers: {
              'Authorization': 'Bearer ${bearerToken[0].token}',
              'Content-Type': 'application/json'
            },
            body: body);
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['status'] == false) {
        results = jsonDecode(response.body)['message'];
      } else {
        results = 'success';
        paystackCode = jsonDecode(response.body)['data'];
      }
    } else if (response.statusCode == 401) {
      results = 'logout';
    } else {
      debugPrint(response.body);
      results = jsonDecode(response.body)['message'];
    }
  } catch (e) {
    if (e is SocketException) {
      results = 'no internet';
      internet = false;
    }
  }
  return results;
}

addMoneyPaystack(amount, nonce) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/paystack/add-money'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode(
            {'amount': amount, 'payment_nonce': nonce, 'payment_id': nonce}));
    if (response.statusCode == 200) {
      await getWalletHistory();
      await getUserDetails();
      paystackCode.clear();
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//flutterwave

addMoneyFlutterwave(amount, nonce) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/flutter-wave/add-money'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode(
            {'amount': amount, 'payment_nonce': nonce, 'payment_id': nonce}));
    if (response.statusCode == 200) {
      await getWalletHistory();
      await getUserDetails();
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//razorpay

addMoneyRazorpay(amount, nonce) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/razerpay/add-money'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode(
            {'amount': amount, 'payment_nonce': nonce, 'payment_id': nonce}));
    if (response.statusCode == 200) {
      await getWalletHistory();
      await getUserDetails();
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//cashfree

Map<String, dynamic> cftToken = {};

getCfToken(money, currency) async {
  cftToken.clear();
  cfSuccessList.clear();
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/cashfree/generate-cftoken'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({'order_amount': money, 'order_currency': currency}));
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['status'] == 'OK') {
        cftToken = jsonDecode(response.body);
        result = 'success';
      } else {
        debugPrint(response.body);
        result = 'failure';
      }
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

Map<String, dynamic> cfSuccessList = {};

cashFreePaymentSuccess() async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/cashfree/add-money-to-wallet-webhooks'),
        headers: {
          'Authorization': 'Bearer ${bearerToken[0].token}',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({
          'orderId': cfSuccessList['orderId'],
          'orderAmount': cfSuccessList['orderAmount'],
          'referenceId': cfSuccessList['referenceId'],
          'txStatus': cfSuccessList['txStatus'],
          'paymentMode': cfSuccessList['paymentMode'],
          'txMsg': cfSuccessList['txMsg'],
          'txTime': cfSuccessList['txTime'],
          'signature': cfSuccessList['signature']
        }));
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['success'] == true) {
        result = 'success';
        await getWalletHistory();
        await getUserDetails();
      } else {
        debugPrint(response.body);
        result = 'failure';
      }
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//edit user profile

updateProfile(name, email, usergender) async {
  dynamic result;
  try {
    var response = http.MultipartRequest(
      'POST',
      Uri.parse('${url}api/v1/user/profile'),
    );
    response.headers
        .addAll({'Authorization': 'Bearer ${bearerToken[0].token}'});
    if (profileImageFile != null) {
      response.files.add(await http.MultipartFile.fromPath(
          'profile_picture', profileImageFile));
    }
    response.fields['email'] = email;
    response.fields['name'] = name;
    response.fields['gender'] = (gender == 'male')
        ? 'male'
        : (gender == 'female')
            ? 'female'
            : 'others';
    var request = await response.send();
    var respon = await http.Response.fromStream(request);
    final val = jsonDecode(respon.body);
    if (request.statusCode == 200) {
      result = 'success';
      if (val['success'] == true) {
        await getUserDetails();
      }
    } else if (request.statusCode == 401) {
      result = 'logout';
    } else if (request.statusCode == 422) {
      debugPrint(respon.body);
      var error = jsonDecode(respon.body)['errors'];
      result = error[error.keys.toList()[0]]
          .toString()
          .replaceAll('[', '')
          .replaceAll(']', '')
          .toString();
    } else {
      debugPrint(val);
      result = jsonDecode(respon.body)['message'];
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';
    }
  }
  return result;
}

updateProfileWithoutImage(name, email, usergender) async {
  dynamic result;
  try {
    var response = http.MultipartRequest(
      'POST',
      Uri.parse('${url}api/v1/user/profile'),
    );
    response.headers
        .addAll({'Authorization': 'Bearer ${bearerToken[0].token}'});
    response.fields['email'] = email;
    response.fields['name'] = name;
    response.fields['gender'] = (gender == 'male')
        ? 'male'
        : (gender == 'female')
            ? 'female'
            : 'others';
    var request = await response.send();
    var respon = await http.Response.fromStream(request);
    final val = jsonDecode(respon.body);
    if (request.statusCode == 200) {
      result = 'success';
      if (val['success'] == true) {
        await getUserDetails();
      }
    } else if (request.statusCode == 401) {
      result = 'logout';
    } else if (request.statusCode == 422) {
      debugPrint(respon.body);
      var error = jsonDecode(respon.body)['errors'];
      result = error[error.keys.toList()[0]]
          .toString()
          .replaceAll('[', '')
          .replaceAll(']', '')
          .toString();
    } else {
      debugPrint(val);
      result = jsonDecode(respon.body)['message'];
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';
    }
  }
  return result;
}

//internet true
internetTrue() {
  internet = true;
  valueNotifierHome.incrementNotifier();
}

//make complaint

List generalComplaintList = [];
getGeneralComplaint(type) async {
  dynamic result;
  try {
    debugPrint('Drops URl Comp');
    var response = await http.get(
      Uri.parse('${url}api/v1/common/complaint-titles?complaint_type=$type'),
      headers: {'Authorization': 'Bearer ${bearerToken[0].token}'},
    );
    if (response.statusCode == 200) {
      generalComplaintList = jsonDecode(response.body)['data'];
      debugPrint('Drops URl Comp 200 $generalComplaintList');
      result = 'success';
    } else if (response.statusCode == 401) {
      debugPrint('Drops URl Comp 401 ${response.body}');
      debugPrint('Drops URl Comp 401 ${response.request}');
      debugPrint('Drops URl Comp 401 ${response.reasonPhrase}');
      result = 'logout';
    } else {
      debugPrint('Drops URl Comp 500');

      debugPrint(response.body);
      result = 'failed';
    }
  } catch (e) {
    debugPrint('Drops URl Comp $e');

    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

makeGeneralComplaint(complaintDesc) async {
  dynamic result;
  try {
    var response =
        await http.post(Uri.parse('${url}api/v1/common/make-complaint'),
            headers: {
              'Authorization': 'Bearer ${bearerToken[0].token}',
              'Content-Type': 'application/json'
            },
            body: jsonEncode({
              'complaint_title_id': generalComplaintList[complaintType]['id'],
              'description': complaintDesc,
            }));
    if (response.statusCode == 200) {
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failed';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

makeRequestComplaint() async {
  dynamic result;
  try {
    var response =
        await http.post(Uri.parse('${url}api/v1/common/make-complaint'),
            headers: {
              'Authorization': 'Bearer ${bearerToken[0].token}',
              'Content-Type': 'application/json'
            },
            body: jsonEncode({
              'complaint_title_id': generalComplaintList[complaintType]['id'],
              'description': complaintDesc,
              'request_id': myHistory[selectedHistory]['id']
            }));
    if (response.statusCode == 200) {
      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failed';
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

//requestStream
StreamSubscription<DatabaseEvent>? requestStreamStart;
StreamSubscription<DatabaseEvent>? requestStreamEnd;
bool userCancelled = false;
bool _requestRefreshInFlight = false;
bool _requestRefreshQueued = false;
String? _queuedRefreshRequestId;
DateTime? _requestRefreshStartedAt;
int _requestRefreshGeneration = 0;

bool _firebaseFlagEnabled(dynamic value) =>
    value == true || value == 1 || value?.toString() == '1';

/// Longest a single ride refresh may hold the "one refresh at a time" gate.
/// getUserDetails itself times out well before this; the watchdog only exists
/// so that no future hang can ever leave the gate closed for good (every later
/// refresh silently queued behind it, the ride never updating again).
const Duration _requestRefreshWatchdog = Duration(seconds: 30);

Future<void> refreshUserRequestState([String? requestId]) async {
  final normalizedId = requestId?.trim();
  if (_requestRefreshInFlight) {
    final started = _requestRefreshStartedAt;
    final stuck = started != null &&
        DateTime.now().difference(started) > _requestRefreshWatchdog;
    if (!stuck) {
      _requestRefreshQueued = true;
      _queuedRefreshRequestId = normalizedId;
      return;
    }
    // The previous refresh never came back: take the gate over.
  }

  final generation = ++_requestRefreshGeneration;
  _requestRefreshInFlight = true;
  _requestRefreshStartedAt = DateTime.now();
  var nextRequestId = normalizedId;
  try {
    do {
      _requestRefreshQueued = false;
      _queuedRefreshRequestId = null;
      ismulitipleride = nextRequestId?.isNotEmpty == true;
      await getUserDetails(id: nextRequestId);
      ismulitipleride = false;
      nextRequestId = _queuedRefreshRequestId;
      // A newer run took the gate over while this one was stuck: stand down.
      if (generation != _requestRefreshGeneration) return;
    } while (_requestRefreshQueued);
  } finally {
    // Only the run that currently owns the gate may release it.
    if (generation == _requestRefreshGeneration) {
      ismulitipleride = false;
      _requestRefreshInFlight = false;
      _requestRefreshStartedAt = null;
      _requestRefreshQueued = false;
      _queuedRefreshRequestId = null;
    }
  }
}

Future<void> _refreshRequestFromApi(String requestId) async {
  await refreshUserRequestState(requestId);
  // «تعديل الوجهة»: the captain's change waiting for an answer comes with the ride
  if (userRequestData.isNotEmpty) DestinationChangeState.fromRide(userRequestData);
  // «وقفة في النص»: the captain's stop waiting for an answer comes with the ride too
  if (userRequestData.isEmpty) MidStopState.clear();
}

streamRequest() {
  requestStreamEnd?.cancel();
  requestStreamStart?.cancel();
  rideStreamUpdate?.cancel();
  rideStreamStart?.cancel();
  requestStreamStart = null;
  requestStreamEnd = null;
  rideStreamUpdate = null;
  rideStreamStart = null;

  final requestId = userRequestData['id']?.toString();
  if (requestId == null || requestId.isEmpty) return;

  requestStreamStart = FirebaseDatabase.instance
      .ref('request-meta/$requestId')
      .onValue
      .handleError((onError) {
    requestStreamStart?.cancel();
  }).listen((event) async {
    final value = event.snapshot.value;
    final metadata = value is Map ? value : null;
    final accepted =
        metadata != null && _firebaseFlagEnabled(metadata['is_accepted']);
    if (value == null || accepted) {
      await _refreshRequestFromApi(requestId);
    }
  });

  requestStreamEnd = FirebaseDatabase.instance
      .ref('requests/$requestId/is_accept')
      .onValue
      .handleError((onError) {
    requestStreamEnd?.cancel();
  }).listen((event) async {
    if (_firebaseFlagEnabled(event.snapshot.value)) {
      await _refreshRequestFromApi(requestId);
    }
  });
}

StreamSubscription<RideLeaf>? rideStreamStart;

StreamSubscription<RideLeaf>? rideStreamUpdate;

streamRide() {
  waitingTime = 0;
  requestStreamEnd?.cancel();
  requestStreamStart?.cancel();
  rideStreamUpdate?.cancel();
  rideStreamStart?.cancel();
  requestStreamStart = null;
  requestStreamEnd = null;
  rideStreamUpdate = null;
  rideStreamStart = null;
  final rideId = userRequestData['id'].toString();
  // Only the handful of state flags the rider reacts to - never the whole
  // request node, which also carries the Driver's GPS trail (see
  // watchRideLeaves). Two groups keep the old two-subscription shape that the
  // rest of the app checks for.
  rideStreamUpdate = watchRideLeaves(
    rideId,
    const ['message_by_driver', 'total_waiting_time'],
  ).handleError((onError) {
    rideStreamUpdate?.cancel();
  }).listen(_onRideLeaf);

  rideStreamStart = watchRideLeaves(
    rideId,
    const [
      'cancelled_by_driver',
      'modified_by_driver',
      'is_trip_start',
      'is_driver_arrived',
      'is_accept',
      'pickup_change',
      'destination_change',
      // «وقفة في النص» and «رحلة مفتوحة» step by step (the server writes them, the ride is read again)
      'stop_change',
      'mid_stop',
      'open_leg',
      'open_end_ask',
      // «🚕 عداد تاكسيستا»: the captain asked for the meter, or the rider's answer took (owner 2026-12-11)
      'meter_state',
    ],
  ).handleError((onError) {
    rideStreamStart?.cancel();
  }).listen(_onRideLeaf);
}

Future<void> _onRideLeaf(RideLeaf leaf) async {
  final rideId = userRequestData['id']?.toString();
  if (rideId == null || rideId.isEmpty) return;
  switch (leaf.key) {
    case 'modified_by_driver':
    case 'is_trip_start':
    case 'is_driver_arrived':
    case 'is_accept':
      await _refreshRequestFromApi(rideId);
      break;
    case 'message_by_driver':
      getCurrentMessages();
      break;
    case 'pickup_change':
      // a pickup-change proposal or answer: read it from the server, never from the node alone
      await PickupChangeState.reload(rideId);
      break;
    case 'destination_change':
      // «تعديل الوجهة»: the captain's change, or its answer; the ride itself (price, destination) read again
      await DestinationChangeState.reload(rideId);
      await _refreshRequestFromApi(rideId);
      break;
    case 'stop_change':
    case 'mid_stop':
    case 'open_leg':
    case 'open_end_ask':
    case 'meter_state':
      await _refreshRequestFromApi(rideId);
      break;
    case 'cancelled_by_driver':
      requestCancelledByDriver = true;
      await refreshUserRequestState();
      break;
    case 'total_waiting_time':
      final parsed = int.tryParse(leaf.value.toString());
      if (parsed != null) {
        waitingTime = parsed;
        valueNotifierBook.incrementNotifier();
      }
      break;
  }
}

/// Backgrounding: close every ride/request listener so nothing is delivered
/// (and exported on the main thread) while the app is away. The reconcile on
/// resume re-creates them through getUserDetails().
void detachRideStreams() {
  requestStreamStart?.cancel();
  requestStreamEnd?.cancel();
  rideStreamStart?.cancel();
  rideStreamUpdate?.cancel();
  requestStreamStart = null;
  requestStreamEnd = null;
  rideStreamStart = null;
  rideStreamUpdate = null;
}

userDelete() async {
  dynamic result;
  try {
    var response = await http
        .post(Uri.parse('${url}api/v1/user/delete-user-account'), headers: {
      'Authorization': 'Bearer ${bearerToken[0].token}',
      'Content-Type': 'application/json'
    });
    if (response.statusCode == 200) {
      pref.remove('Bearer');

      result = 'success';
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';
      internet = false;
    }
  }
  return result;
}

//request notification
List notificationHistory = [];
Map<String, dynamic> notificationHistoryPage = {};

getnotificationHistory() async {
  dynamic result;

  try {
    var response = await http.get(
        Uri.parse('${url}api/v1/notifications/get-notification'),
        headers: {'Authorization': 'Bearer ${bearerToken[0].token}'});
    if (response.statusCode == 200) {
      notificationHistory = jsonDecode(response.body)['data'];
      notificationHistoryPage = jsonDecode(response.body)['meta'];
      result = 'success';
      valueNotifierHome.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
      valueNotifierHome.incrementNotifier();
    }
    notificationHistory.removeWhere((element) => element.isEmpty);
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';

      internet = false;
      valueNotifierHome.incrementNotifier();
    }
  }
  return result;
}

getNotificationPages(id) async {
  dynamic result;

  try {
    var response = await http.get(
        Uri.parse('${url}api/v1/notifications/get-notification?$id'),
        headers: {'Authorization': 'Bearer ${bearerToken[0].token}'});
    if (response.statusCode == 200) {
      List list = jsonDecode(response.body)['data'];
      // ignore: avoid_function_literals_in_foreach_calls
      list.forEach((element) {
        notificationHistory.add(element);
      });
      notificationHistoryPage = jsonDecode(response.body)['meta'];
      result = 'success';
      valueNotifierHome.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
      valueNotifierHome.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';

      internet = false;
      valueNotifierHome.incrementNotifier();
    }
  }
  return result;
}

//delete notification
deleteNotification(id) async {
  dynamic result;

  try {
    var response = await http.get(
        Uri.parse('${url}api/v1/notifications/delete-notification/$id'),
        headers: {'Authorization': 'Bearer ${bearerToken[0].token}'});
    if (response.statusCode == 200) {
      result = 'success';
      valueNotifierHome.incrementNotifier();
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = 'failure';
      valueNotifierHome.incrementNotifier();
    }
  } catch (e) {
    if (e is SocketException) {
      result = 'no internet';

      internet = false;
      valueNotifierHome.incrementNotifier();
    }
  }
  return result;
}

sharewalletfun({mobile, role, amount}) async {
  dynamic result;
  try {
    var response = await http.post(
        Uri.parse('${url}api/v1/payment/wallet/transfer-money-from-wallet'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${bearerToken[0].token}',
        },
        body: jsonEncode({'mobile': mobile, 'role': role, 'amount': amount}));
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['success'] == true) {
        result = 'success';
      } else {
        debugPrint(response.body);
        result = 'failed';
      }
    } else if (response.statusCode == 401) {
      result = 'logout';
    } else {
      debugPrint(response.body);
      result = jsonDecode(response.body)['message'];
    }
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    }
  }
  return result;
}

sendOTPtoEmail(String email) async {
  dynamic result;
  try {
    var response = await http
        .post(Uri.parse('${url}api/v1/send-mail-otp'), body: {'email': email});
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['success'] == true) {
        result = 'success';
      } else {
        debugPrint(response.body);
        result = 'failed';
      }
    } else if (response.statusCode == 422) {
      debugPrint(response.body);
      var error = jsonDecode(response.body)['errors'];
      result = error[error.keys.toList()[0]]
          .toString()
          .replaceAll('[', '')
          .replaceAll(']', '')
          .toString();
    } else {
      try {
        final body = jsonDecode(response.body);
        result = body is Map && body['message'] != null
            ? body['message'].toString()
            : 'تعذر إرسال رمز التحقق. حاول مرة أخرى.';
      } catch (_) {
        result = 'تعذر إرسال رمز التحقق. حاول مرة أخرى.';
      }
    }
    return result;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
      result = 'no internet';
    } else {
      result = 'تعذر الاتصال بخدمة التحقق.';
    }
  }
  return result;
}

emailVerify(String email, otpNumber) async {
  dynamic val;
  try {
    var response = await http.post(Uri.parse('${url}api/v1/validate-email-otp'),
        body: {"email": email, "otp": otpNumber});
    if (response.statusCode == 200) {
      if (jsonDecode(response.body)['success'] == true) {
        val = 'success';
      } else {
        debugPrint(response.body);
        val = 'failed';
      }
    } else if (response.statusCode == 422) {
      debugPrint(response.body);
      var error = jsonDecode(response.body)['errors'];
      val = error[error.keys.toList()[0]]
          .toString()
          .replaceAll('[', '')
          .replaceAll(']', '')
          .toString();
    } else {
      val = 'Something went wrong';
    }
    return val;
  } catch (e) {
    if (e is SocketException) {
      internet = false;
    }
  }
}
