// ignore_for_file: invalid_use_of_protected_member
part of '../map_page.dart';

extension _MapDestinationState on _MapsState {
  bool get hasPickupAndDrop =>
      addressList.any((element) => element.type == 'pickup') &&
      addressList.any((element) => element.type == 'drop');

  void resetDestinationEntry() {
    _chosenPlace = null;
    addressList.removeWhere((element) => element.type == 'drop');
    _pickupSearchController.clear();
    dropAddressController.clear();
    _found = const [];
    infoMessage = '';
    _sessionToken = null;
    _pickaddress = false;
    _dropaddress = true;
    _bottom = 1;
  }

  /// Run a destination-entry tap exclusively: rapid repeat taps while the
  /// first one is still resolving the pickup or showing the next page are
  /// ignored instead of racing (duplicate pickups, stacked pages).
  Future<void> runDestinationEntryOnce(Future<void> Function() action) =>
      _destinationEntry.run(action);

  Future<void> prepareDestinationEntry(Size media) async {
    setState(resetDestinationEntry);
    await ensurePickupForDestination();
    if (mounted) setState(() {});
  }

  /// The pickup for a trip: the phone's own place (its address asked once, through the server's
  /// shared cache), or the one the rider chose by hand in «من أين» / the search, which stays.
  /// Never the map's centre: panning the home map changes nothing.
  Future<bool> ensurePickupForDestination() async {
    final existing = addressList.where((element) => element.type == 'pickup');
    final device = currentLocation is LatLng ? currentLocation as LatLng : null;
    if (existing.isNotEmpty) {
      if (_pickupByHand || device == null) return true;
      final at = existing.first.latlng;
      // still where the phone is (one ~30 m address cell): nothing to ask
      if (calculateDistance(at.latitude, at.longitude, device.latitude, device.longitude) < 40) return true;
    }

    final pickupLatLng = device ?? center;
    if (pickupLatLng.latitude == 0 && pickupLatLng.longitude == 0) {
      return existing.isNotEmpty;
    }

    final pickupAddress = (await geoCoding(pickupLatLng.latitude, pickupLatLng.longitude))?.trim() ?? '';
    // no address here: an older pickup still serves; none at all cannot
    if (pickupAddress.isEmpty) return addressList.any((element) => element.type == 'pickup');
    // the rider chose one by hand while the address was on its way
    if (_pickupByHand) return true;

    final now = addressList.where((element) => element.type == 'pickup');
    if (now.isNotEmpty) {
      now.first
        ..address = pickupAddress
        ..latlng = pickupLatLng;
    } else {
      addressList.add(
        AddressList(
          id: '1',
          type: 'pickup',
          address: pickupAddress,
          pickup: true,
          latlng: pickupLatLng,
          name: userDetails['name'],
          number: userDetails['mobile'],
        ),
      );
    }
    return true;
  }

  /// Back on the home screen: the pickup is the phone's place again (a hand-picked one was for the
  /// trip being planned).
  void _restoreHomePickup() {
    if (!_pickupByHand) return;
    _pickupByHand = false;
    addressList.removeWhere((element) => element.type == 'pickup');
    if (currentLocation is LatLng) center = currentLocation as LatLng;
    unawaited(ensurePickupForDestination().then((_) {
      if (mounted) setState(() {});
    }));
  }

  Future<void> openDropLocationPicker() async {
    _found = const [];
    final pickupReady = await ensurePickupForDestination();
    if (!mounted) return;

    if (!pickupReady) {
      setState(() {
        infoMessage = languageDirection == 'rtl'
            ? 'تعذر تحديد نقطة الانطلاق. فعّل الموقع وحاول مرة أخرى.'
            : 'Could not determine your pickup point. Enable location and try again.';
      });
      return;
    }

    final selected = await guardedPush<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DropLocation(returnSelectionOnly: true, startAt: _chosenPlace),
      ),
    );
    if (!mounted || selected != true) return;
    final drop = addressList.where((element) => element.type == 'drop');
    if (drop.isNotEmpty) {
      dropAddressController.text = drop.first.address;
      _chosenPlace = (address: drop.first.address, at: drop.first.latlng);
    }
    _pickaddress = false;
    _dropaddress = false;
    _found = const [];
    infoMessage = '';
    setState(() {});
  }

  Future<void> selectRecentDestination(
    Map<dynamic, dynamic> recent, {
    bool navigateAfterSelection = true,
  }) async {
    final coordinates = recent['latlng'];
    if (coordinates is! List || coordinates.length < 2) return;
    final destination = LatLng(
      (coordinates[0] as num).toDouble(),
      (coordinates[1] as num).toDouble(),
    );
    final address = recent['address']?.toString() ?? '';

    if (_pickaddress) {
      _setPickup(address, destination);
      return;
    }

    final pickupReady = await ensurePickupForDestination();
    if (!mounted) return;
    if (!pickupReady) {
      setState(() {
        infoMessage = languageDirection == 'rtl'
            ? 'تعذر تحديد نقطة الانطلاق. فعّل الموقع وحاول مرة أخرى.'
            : 'Could not determine your pickup point. Enable location and try again.';
      });
      return;
    }

    _setDestination(address, destination);
    if (navigateAfterSelection) navigateWhenRouteReady();
  }

  Future<void> selectFavoriteDestination(
    Map<dynamic, dynamic> favorite, {
    bool navigateAfterSelection = true,
  }) async {
    final latitude = _quickCoordinate(favorite['pick_lat']);
    final longitude = _quickCoordinate(favorite['pick_lng']);
    final address = favorite['pick_address']?.toString().trim() ?? '';
    if (latitude == null || longitude == null || address.isEmpty) return;

    if (_pickaddress) {
      _setPickup(address, LatLng(latitude, longitude));
      return;
    }

    final pickupReady = await ensurePickupForDestination();
    if (!mounted) return;
    if (!pickupReady) {
      setState(() {
        infoMessage = languageDirection == 'rtl'
            ? 'تعذر تحديد نقطة الانطلاق. فعّل الموقع وحاول مرة أخرى.'
            : 'Could not determine your pickup point. Enable location and try again.';
      });
      return;
    }

    _setDestination(address, LatLng(latitude, longitude));
    if (navigateAfterSelection) navigateWhenRouteReady();
  }

  /// A tap on a search result: the place is found first (its row turns while it is), and a place that cannot be
  /// found says so instead of doing nothing.
  Future<void> selectFoundPlace(FoundPlace place) async {
    if (_openingPlace != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _openingPlace = place.id);
    final point = await PlaceSearch.locate(place, session: _sessionToken);
    if (!mounted) return;
    _openingPlace = null;
    if (point == null) {
      setState(() => infoMessage = languageDirection == 'rtl'
          ? 'ما قدرناش نفتحوا المكان هذا. جرّب مرة ثانية أو اختاره من الخريطة.'
          : 'Could not open this place. Try again or choose it on the map.');
      return;
    }
    _sessionToken = null;
    if (_pickaddress) {
      _setPickup(place.address, point);
      return;
    }
    _setDestination(place.address, point);
    _rememberRecentDestination(place.address, point);
  }

  void _setDestination(String address, LatLng point) {
    _chosenPlace = (address: address, at: point);
    addressList.removeWhere((element) => element.type == 'drop');
    addressList.add(
      AddressList(
        id: '2',
        type: 'drop',
        address: address,
        pickup: false,
        latlng: point,
      ),
    );
    dropAddressController.text = address;
    polyList.clear();
    _found = const [];
    infoMessage = '';
    _pickaddress = false;
    _dropaddress = false;
    setState(() {});
  }

  void _setPickup(String address, LatLng point) {
    final pickups = addressList.where((element) => element.type == 'pickup');
    if (pickups.isEmpty) {
      addressList.add(
        AddressList(
          id: '1',
          type: 'pickup',
          pickup: true,
          address: address,
          latlng: point,
          name: userDetails['name'],
          number: userDetails['mobile'],
        ),
      );
    } else {
      pickups.first
        ..address = address
        ..latlng = point;
    }
    center = point;
    _pickupByHand = true;
    polyList.clear();
    _pickupSearchController.clear();
    pickupAddressController.clear();
    _found = const [];
    infoMessage = '';
    _pickaddress = false;
    _dropaddress = !addressList.any((element) => element.type == 'drop');
    setState(() {});
  }

  void _rememberRecentDestination(String address, LatLng point) {
    recentSearchesList.removeWhere(
      (item) => item is Map && item['address']?.toString() == address,
    );
    recentSearchesList.add({
      'address': address,
      'id': '2',
      'type': 'drop',
      'pickup': false,
      'latlng': [point.latitude, point.longitude],
    });
    while (recentSearchesList.length > 4) {
      recentSearchesList.removeAt(0);
    }
    pref.setString('recentsearch', jsonEncode(recentSearchesList));
  }

  Map<dynamic, dynamic>? quickFavorite(String addressName) {
    for (final value in favAddress) {
      if (value is Map &&
          value['address_name']?.toString().toLowerCase() ==
              addressName.toLowerCase()) {
        return value;
      }
    }
    return null;
  }

  Future<void> useQuickFavorite(
    Size media,
    String addressName,
  ) async {
    final favorite = quickFavorite(addressName);
    if (favorite == null) {
      await guardedPush(
        context,
        MaterialPageRoute(
          builder: (_) => DropLocation(
            from: 'favourite',
            favName: addressName,
          ),
        ),
      );
      if (mounted) setState(() {});
      return;
    }

    final pickupReady = await ensurePickupForDestination();
    if (!mounted) return;
    if (!pickupReady) {
      setState(() {
        infoMessage = languageDirection == 'rtl'
            ? 'تعذر تحديد نقطة الانطلاق. فعّل الموقع وحاول مرة أخرى.'
            : 'Could not determine your pickup point. Enable location and try again.';
      });
      return;
    }

    final latitude = _quickCoordinate(favorite['pick_lat']);
    final longitude = _quickCoordinate(favorite['pick_lng']);
    final address = favorite['pick_address']?.toString().trim() ?? '';
    if (latitude == null || longitude == null || address.isEmpty) {
      await prepareDestinationEntry(media);
      return;
    }

    addressList.removeWhere((element) => element.type == 'drop');
    addressList.add(
      AddressList(
        id: '2',
        type: 'drop',
        address: address,
        pickup: false,
        latlng: LatLng(latitude, longitude),
      ),
    );
    polyList.clear();
    infoMessage = '';
    setState(() {});
    navigateWhenRouteReady();
  }

  double? _quickCoordinate(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  void navigateWhenRouteReady() {
    if (!hasPickupAndDrop) return;
    polyList.clear();
    navigate();
  }
}
