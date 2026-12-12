part of '../drop_loc_select.dart';

mixin _DropLocationController on State<DropLocation>, WidgetsBindingObserver {
  GoogleMapController? _controller;
  final fm.MapController _fmController = fm.MapController();
  late PermissionStatus permission;
  Location location = Location();
  String _state = '';
  bool _isLoading = false;
  String? _sessionToken;
  List<FoundPlace> _found = const [];
  String? _openingPlace;
  String _searchNote = '';
  // the home map's place until getLocs finds a better one
  LatLng _center = center;
  LatLng _centerLocation = center;

  /// the place whose address is already known: the map standing on it asks for nothing
  LatLng? _knownAt;
  TextEditingController search = TextEditingController();
  String favNameText = '';
  bool _locationDenied = false;
  bool favAddressAdd = false;
  bool _getDropDetails = false;
  TextEditingController buyerName = TextEditingController();
  TextEditingController buyerNumber = TextEditingController();
  TextEditingController instructions = TextEditingController();
  final _debouncer = Debouncer(milliseconds: 1000);
  bool useMyDetails = false;
  LatLng? _lastRequestedLocation;
  bool _isMapMoving = false;

  void _onMapCreated(GoogleMapController controller) {
    if (!mounted) {
      controller.dispose();
      return;
    }
    setState(() {
      _controller = controller;
      _controller?.setMapStyle(mapStyle);
    });
  }

  Future<void> _settleMapSelection() async {
    if (!mounted) return;
    if (_isMapMoving) setState(() => _isMapMoving = false);

    final requestedLocation = _centerLocation;
    if (_lastRequestedLocation == requestedLocation &&
        dropAddressConfirmation.isNotEmpty) {
      return;
    }
    _lastRequestedLocation = requestedLocation;

    final known = _knownAt;
    if (known != null &&
        dropAddressConfirmation.isNotEmpty &&
        calculateDistance(known.latitude, known.longitude, requestedLocation.latitude, requestedLocation.longitude) < 15) {
      setState(() => _center = requestedLocation);
      return;
    }
    // the old address is not this place's: nothing to confirm until the new one is here
    setState(() {
      _knownAt = null;
      _center = requestedLocation;
      dropAddressConfirmation = '';
    });

    final address = await geoCoding(
      requestedLocation.latitude,
      requestedLocation.longitude,
    );
    if (!mounted || _centerLocation != requestedLocation) return;

    setState(() {
      _center = requestedLocation;
      final found = address?.trim() ?? '';
      dropAddressConfirmation = found.isNotEmpty ? found : (languageDirection == 'rtl' ? 'نقطة محددة على الخريطة' : 'A point on the map');
    });
  }

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    dropAddressConfirmation = '';
    useMyDetails = false;

    getLocs();
    super.initState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (isDarkTheme == true) {
      await rootBundle.loadString('assets/dark.json').then((value) {
        mapStyle = value;
      });
    } else {
      await rootBundle.loadString('assets/map_style_black.json').then((value) {
        mapStyle = value;
      });
    }
    if (state == AppLifecycleState.resumed) {
      if (_controller != null) {
        _controller?.setMapStyle(mapStyle);
        valueNotifierHome.incrementNotifier();
      }
      if (locationAllowed == true) {
        if (positionStream == null || positionStream!.isPaused) {
          positionStreamData();
        }
      }
    }
  }

  @override
  void dispose() {
    _debouncer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _controller = null;
    search.dispose();
    buyerName.dispose();
    buyerNumber.dispose();
    instructions.dispose();

    super.dispose();
  }

  /// Where the map opens: the place just chosen in the search, the one being edited, the trip's own point, else
  /// where the phone is.
  Future<void> getLocs() async {
    final from = widget.from;
    AddressList? of(String type) => addressList.where((a) => a.type == type).firstOrNull;
    final edited = from is int && from < addressList.length ? addressList[from] : null;
    if (edited != null) {
      buyerName.text = '${edited.name ?? ''}';
      buyerNumber.text = '${edited.number ?? ''}';
      instructions.text = '${edited.instructions ?? ''}';
    }
    final kept = edited ?? (from == 'favourite' ? null : (widget.selectingPickup || from == 'add stop' ? of('pickup') : of('drop') ?? of('pickup')));
    final start = widget.startAt ?? (kept == null ? null : (address: kept.address, at: kept.latlng));
    if (start != null) {
      _center = _centerLocation = start.at;
      dropAddressConfirmation = start.address;
      _knownAt = start.at;
    } else {
      permission = await location.hasPermission();
      if (permission == PermissionStatus.granted || permission == PermissionStatus.grantedLimited) {
        final here = await geolocs.Geolocator.getLastKnownPosition() ??
            await geolocs.Geolocator.getCurrentPosition(desiredAccuracy: geolocs.LocationAccuracy.low);
        _center = _centerLocation = LatLng(here.latitude, here.longitude);
      }
    }
    if (!mounted) return;
    setState(() {
      _state = '3';
      _isLoading = false;
    });
  }

  void _moveTo(LatLng at, double zoom) {
    if (mapType == 'google') {
      _controller?.animateCamera(CameraUpdate.newLatLngZoom(at, zoom));
    } else {
      _fmController.move(fmlt.LatLng(at.latitude, at.longitude), zoom);
    }
  }

  void _searchPlaces(String value) {
    final query = value.trim();
    if (query.isEmpty) _sessionToken = null;
    _debouncer.run(() async {
      if (!mounted || search.text.trim() != query) return;
      if (query.length < PlaceSearch.minLetters) {
        setState(() {
          _found = const [];
          _searchNote = '';
        });
        return;
      }
      _sessionToken ??= const Uuid().v4();
      final found = await PlaceSearch.find(query, near: _center, session: _sessionToken);
      if (!mounted || search.text.trim() != query) return;
      setState(() {
        _found = found ?? const [];
        _searchNote = _found.isNotEmpty
            ? ''
            : languageDirection == 'rtl'
                ? (found == null ? 'ما قدرناش نبحثوا توا. جرّب مرة ثانية.' : 'ما لقيناش المكان هذا. حرّك الخريطة واختاره.')
                : (found == null ? 'Could not search now. Try again.' : 'Nothing found. Move the map to choose it.');
      });
    });
  }

  /// the map goes to the chosen result, close enough to pick the street beside it
  Future<void> _openFound(FoundPlace place) async {
    if (_openingPlace != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _openingPlace = place.id);
    final at = await PlaceSearch.locate(place, session: _sessionToken);
    if (!mounted) return;
    setState(() {
      _openingPlace = null;
      if (at == null) {
        _searchNote = languageDirection == 'rtl' ? 'ما قدرناش نفتحوا المكان هذا. جرّب مرة ثانية.' : 'Could not open this place. Try again.';
        return;
      }
      _sessionToken = null;
      _searchNote = '';
      _found = const [];
      search.clear();
      _center = _centerLocation = at;
      _knownAt = at;
      dropAddressConfirmation = place.address;
    });
    if (at != null) _moveTo(at, 17);
  }

  navigateLogout() {
    Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const Login()),
        (route) => false);
  }

  popFunction() {
    if (_getDropDetails == true) {
      return false;
    } else {
      addressList.removeWhere((element) => element.id == 'drop');
      return true;
    }
  }
}
