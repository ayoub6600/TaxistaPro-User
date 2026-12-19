// ignore_for_file: invalid_use_of_protected_member, deprecated_member_use
part of '../map_page.dart';

extension _MapLocationServices on _MapsState {
  Future<void> recenterMap() async {
    if (locationAllowed == true) {
      final target =
          currentLocation is LatLng ? currentLocation as LatLng : center;
      if (mapType == 'google') {
        await _controller?.animateCamera(
          CameraUpdate.newLatLngZoom(target, 16),
        );
      } else {
        _fmController.move(
          fmlt.LatLng(target.latitude, target.longitude),
          12,
        );
      }
      center = target;
      return;
    }

    if (serviceEnabled == true) {
      setState(() => _locationDenied = true);
      return;
    }

    await getLocationPermission();
    if (await geolocs.GeolocatorPlatform.instance.isLocationServiceEnabled()) {
      if (mounted) setState(() => _locationDenied = true);
    }
  }

  void navigateLogout() {
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const Login()),
      (_) => false,
    );
  }

  void navigate() {
    ismulitipleride = false;
    if (choosenTransportType == 0) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => BookingConfirmation()),
        (_) => false,
      );
    } else if (choosenTransportType == 1) {
      guardedPush(
        context,
        MaterialPageRoute(builder: (_) => DropLocation()),
      );
    }
  }

  Future<void> getLocs() async {
    if (signKey == '' || packageName == '') {
      final buildKeys = await PackageInfo.fromPlatform();
      signKey = buildKeys.buildSignature;
      packageName = buildKeys.packageName;
    }

    myBearings.clear();
    addressList.clear();
    _pickupByHand = false;
    serviceEnabled = await location.serviceEnabled();
    polyline.clear();
    pinLocationIcon = await _carIcon('assets/images/top-taxi.png', 80);
    deliveryIcon = await _carIcon('assets/images/deliveryicon.png', 40);
    bikeIcon = await _carIcon('assets/images/bike.png', 40);

    permission = await geolocs.GeolocatorPlatform.instance.checkPermission();
    if (!mounted) return;

    if (permission == geolocs.LocationPermission.denied ||
        permission == geolocs.LocationPermission.deniedForever ||
        serviceEnabled == false) {
      gettingPerm++;
      state = gettingPerm > 1 || locationAllowed == false ? '3' : '2';
      locationAllowed = false;
      _loading = false;
      setState(() {});
      fdbfun();
      return;
    }

    final lastPosition = await geolocs.Geolocator.getLastKnownPosition();
    final position = lastPosition ??
        await geolocs.Geolocator.getCurrentPosition(
          desiredAccuracy: geolocs.LocationAccuracy.low,
        );
    if (!mounted) return;

    final locatedCenter = LatLng(position.latitude, position.longitude);
    center = locatedCenter;
    currentLocation = locatedCenter;
    _centerLocation = locatedCenter;
    locationAllowed = true;
    state = '3';
    _loading = false;
    setState(() {});
    if (userRequestData.isEmpty) unawaited(MarketSwitch.look(context, position.latitude, position.longitude));

    if (positionStream == null || positionStream!.isPaused) {
      positionStreamData();
    }
    fdbfun();
    // the home pickup is the phone's place: its address once now (the map's moves never ask)
    unawaited(ensurePickupForDestination().then((_) {
      if (mounted) setState(() {});
    }));
  }

  Future<void> getLocationPermission() async {
    if (permission == geolocs.LocationPermission.denied ||
        permission == geolocs.LocationPermission.deniedForever) {
      if (permission != geolocs.LocationPermission.deniedForever) {
        await perm.Permission.location.request();
      }
      if (serviceEnabled == false) await location.requestService();
    } else if (serviceEnabled == false) {
      await location.requestService();
    }
    if (!mounted) return;
    setState(() => _loading = true);
    await getLocs();
  }

  /// the real cars around [spot] (the moved pin), and the city's numbers for it
  void carsAround(LatLng spot) {
    _carsCenter = spot;
    lowerLat = spot.latitude - (lat * 1.24);
    lowerLon = spot.longitude - (lon * 1.24);
    greaterLat = spot.latitude + (lat * 1.24);
    greaterLon = spot.longitude + (lon * 1.24);
    lower = geo.encode(lowerLon, lowerLat);
    higher = geo.encode(greaterLon, greaterLat);
    unawaited(HomeCaptainsLoader.around(spot.latitude, spot.longitude));
  }

  void fdbfun() {
    _carsCenter = center;
    unawaited(HomeCaptainsLoader.around(center.latitude, center.longitude));
    lowerLat = center.latitude - (lat * 1.24);
    lowerLon = center.longitude - (lon * 1.24);
    greaterLat = center.latitude + (lat * 1.24);
    greaterLon = center.longitude + (lon * 1.24);
    lower = geo.encode(lowerLon, lowerLat);
    higher = geo.encode(greaterLon, greaterLat);
    fdb = FirebaseDatabase.instance
        .ref('drivers')
        .orderByChild('g')
        .startAt(lower)
        .endAt(higher);
  }
}

/// The car pictures are decoded once per app run: the home page is rebuilt from scratch often
/// (back from a ride, a booking, a page that resets home), and each time it decoded them again.
final Map<String, Future<BitmapDescriptor>> _carIcons = {};

Future<BitmapDescriptor> _carIcon(String asset, int width) =>
    _carIcons['$asset@$width'] ??= _assetPng(asset, width).then(BitmapDescriptor.fromBytes);

Future<Uint8List> _assetPng(String path, int width) async {
  final data = await rootBundle.load(path);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: width);
  final frame = await codec.getNextFrame();
  return (await frame.image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}
