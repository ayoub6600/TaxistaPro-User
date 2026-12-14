import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../places/place_search.dart';
import 'voice_assistant_api.dart';

/// A place the city has not learned yet, looked up with the app's own search (the one behind «وين ماشي؟»: the
/// rider's city first, its answers kept on the phone). One search and at most two place lookups for a phrase;
/// after the rider confirms, the server knows the phrase and no phone asks again.
class VoiceFinder {
  /// tests give their own
  static Future<List<FoundPlace>?> Function(String query, LatLng near, String session) search =
      (query, near, session) => PlaceSearch.find(query, near: near, session: session);
  static Future<LatLng?> Function(FoundPlace place, String session) locate = (place, session) => PlaceSearch.locate(place, session: session);
  static String? Function(LatLng at) cityBox = PlaceSearch.cityBox;

  static const _tries = 2;

  /// the first answer inside the rider's city (any answer when he stands outside every city); null: not found
  static Future<VoiceFound?> find(String query, LatLng near) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    final session = 'voice-${DateTime.now().microsecondsSinceEpoch}';
    final places = await search(q, near, session);
    if (places == null || places.isEmpty) return null;
    final box = _box(cityBox(near));
    for (final place in places.take(_tries)) {
      final at = await locate(place, session);
      if (at == null) continue;
      if (box != null && !_inside(box, at)) continue;
      return VoiceFound(name: place.title, address: place.address, lat: at.latitude, lng: at.longitude);
    }
    return null;
  }

  /// «south,west|north,east» as PlaceSearch.cityBox writes it
  static List<double>? _box(String? text) {
    if (text == null) return null;
    final n = [for (final part in text.split(RegExp('[,|]'))) double.tryParse(part)];
    return n.length == 4 && !n.contains(null) ? [for (final v in n) v!] : null;
  }

  static bool _inside(List<double> b, LatLng at) => at.latitude >= b[0] && at.latitude <= b[2] && at.longitude >= b[1] && at.longitude <= b[3];
}
