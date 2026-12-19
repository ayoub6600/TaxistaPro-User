part of '../map_page.dart';

/// The cars on the home map: drawn from the `drivers` query, a car that moved more than 100 m
/// slides to its new spot in 1.5 s.
///
/// Light by design: markers are found by id (no string scans), each car has at most one slide
/// (a new spot restarts it from where the car is, and every slide is disposed), and however
/// many cars slide, the map gets one marker update per frame.
extension _MapAnimationHelpers on _MapsState {
  double getBearing(LatLng begin, LatLng end) {
    final lat = (begin.latitude - end.latitude).abs();
    final lng = (begin.longitude - end.longitude).abs();

    if (lat == 0 && lng == 0) return 0;
    if (lat == 0) return begin.longitude < end.longitude ? 90 : 270;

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

    return 0;
  }

  /// Applies one `drivers` event to [myMarkers]. Safe to run on every rebuild: the same event
  /// changes nothing the second time.
  void _syncHomeCars(DatabaseEvent event) {
    final read = HomeCarSync.read(
      event.snapshot.children.map((c) => c.value),
      transportType: choosenTransportType,
      privacyMeters: homeCarPrivacyMeters,
      now: DateTime.now(),
    );
    final byId = <String, Marker>{
      for (final m in myMarkers.whereType<Marker>()) m.markerId.value: m,
    };
    for (final car in read.show) {
      final icon = choosenTransportType == 1
          ? (car.icon == 'truck' ? deliveryIcon : bikeIcon)
          : (car.icon == 'taxi' ? pinLocationIcon : bikeIcon);
      // the car pictures are still loading (getLocs): the cars come with the next event
      if (icon is! BitmapDescriptor) continue;
      final drawn = byId[car.markerId];
      if (drawn == null) {
        myMarkers.add(Marker(
          markerId: MarkerId(car.markerId),
          rotation: (myBearings[car.driverId] as double?) ?? 0.0,
          position: LatLng(car.lat, car.lng),
          icon: icon,
        ));
        continue;
      }
      final to = LatLng(car.lat, car.lng);
      if (drawn.position == to || _carTargets[car.markerId] == to) continue;
      final moved = calculateDistance(drawn.position.latitude, drawn.position.longitude, to.latitude, to.longitude);
      if (moved is num && moved > 100) {
        _slideCar(car.markerId, car.driverId, drawn.position, to, icon);
      }
    }
    if (read.hide.isNotEmpty) {
      myMarkers.removeWhere((m) => m is Marker && read.hide.contains(m.markerId.value));
      read.hide.forEach(_stopCar);
    }
    HomeMapCars.settle(myMarkers, _carsCenter ?? _homePickupPoint, present: read.present);
  }

  void _slideCar(String id, String driverId, LatLng from, LatLng to, BitmapDescriptor icon) {
    _stopCar(id);
    final bearing = getBearing(from, to);
    myBearings[driverId] = bearing;
    _carTargets[id] = to;
    final slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    _carSlides[id] = slide;
    final curve = Tween<double>(begin: 0, end: 1).animate(slide);
    curve.addListener(() {
      final at = myMarkers.indexWhere((m) => m is Marker && m.markerId.value == id);
      // the car left the map (off, busy, too far): its slide ends with it
      if (at < 0) return _endSlide(id, slide);
      final v = curve.value;
      myMarkers[at] = Marker(
        markerId: MarkerId(id),
        position: LatLng(v * to.latitude + (1 - v) * from.latitude, v * to.longitude + (1 - v) * from.longitude),
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        flat: true,
        rotation: bearing,
        draggable: false,
      );
      _queueCarsFrame();
    });
    slide.addStatusListener((status) {
      if (status == AnimationStatus.completed) _endSlide(id, slide);
    });
    slide.forward();
  }

  void _stopCar(String id) {
    _carTargets.remove(id);
    _carSlides.remove(id)?.dispose();
  }

  /// Ends a slide from inside its own callbacks: stopped now, disposed once they have returned.
  void _endSlide(String id, AnimationController slide) {
    if (!identical(_carSlides[id], slide)) return;
    _carSlides.remove(id);
    _carTargets.remove(id);
    slide.stop();
    scheduleMicrotask(slide.dispose);
  }

  /// One marker update for the map per frame, however many cars moved in it.
  void _queueCarsFrame() {
    if (_carsFrameQueued) return;
    _carsFrameQueued = true;
    scheduleMicrotask(() {
      _carsFrameQueued = false;
      if (!_mapMarkerSC.isClosed) _mapMarkerSink.add(List<Marker>.of(myMarkers.whereType<Marker>()));
    });
  }
}
