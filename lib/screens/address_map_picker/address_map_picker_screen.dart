import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';

import 'package:jara_market/services/osm_geocoding_service.dart';

/// Drop a pin on the exact spot the rider should come to.
///
/// Geocoding a typed address gets you to the street; it does not get you to
/// the gate. For delivery, the difference is a phone call per order, so the
/// customer gets the final say on the point -- and because they confirm what
/// they see, the coordinates stop being a guess we made on their behalf.
///
/// Returns the confirmed [OsmPlace] via `Get.back(result:)`, or nothing if
/// the customer backs out.
class AddressMapPickerScreen extends StatefulWidget {
  const AddressMapPickerScreen({super.key});

  @override
  State<AddressMapPickerScreen> createState() => _AddressMapPickerScreenState();
}

class _AddressMapPickerScreenState extends State<AddressMapPickerScreen> {
  final MapController _map = MapController();

  /// Falls back to Lagos only when the caller knows nothing -- a map opening
  /// on the middle of the ocean reads as broken.
  static const LatLng _fallback = LatLng(6.5244, 3.3792);

  late LatLng _center;
  OsmPlace? _resolved;
  /// First tile failure, surfaced on screen. Null while tiles are fine.
  String? _tileError;
  bool _looking = false;
  bool _locating = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    final args = (Get.arguments as Map?) ?? const {};
    final lat = args['latitude'];
    final lng = args['longitude'];
    _center = (lat is num && lng is num && !(lat == 0 && lng == 0))
        ? LatLng(lat.toDouble(), lng.toDouble())
        : _fallback;
    _resolveLabel(_center);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Reverse-geocodes after the map settles. Firing on every frame of a drag
  /// would hammer Nominatim and get this app blocked.
  void _scheduleResolve(LatLng point) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      _resolveLabel(point);
    });
  }

  Future<void> _resolveLabel(LatLng point) async {
    if (!mounted) return;
    setState(() => _looking = true);
    final place = await OsmGeocodingService.reverse(
        point.latitude, point.longitude);
    if (!mounted) return;
    setState(() {
      _looking = false;
      // Keep the pin wherever the customer left it even if the lookup fails;
      // an un-named point is still a deliverable one.
      _resolved = place ??
          OsmPlace(
            latitude: point.latitude,
            longitude: point.longitude,
            displayName: 'Dropped pin',
          );
    });
  }

  Future<void> _goToMyLocation() async {
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'Location services are off.';
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw 'Location permission denied.';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 15));
      final point = LatLng(pos.latitude, pos.longitude);
      _map.move(point, 17);
      setState(() => _center = point);
      _resolveLabel(point);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Couldn\'t get your location. $e'),
        ));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = _resolved;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: const Text(
          'Set exact location',
          style: TextStyle(
              color: Colors.black,
              fontFamily: 'Poppins',
              fontSize: 16,
              fontWeight: FontWeight.w600),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: _center,
                    initialZoom: 16,
                    minZoom: 4,
                    // Past maxNativeZoom flutter_map upscales the deepest
                    // real tile rather than going blank. Worth allowing
                    // here more than anywhere: this screen exists so the
                    // customer can pin their gate rather than their
                    // street, and a hard stop makes two neighbouring
                    // compounds impossible to tell apart.
                    maxZoom: 21,
                    onPositionChanged: (camera, hasGesture) {
                      _center = camera.center;
                      if (hasGesture) _scheduleResolve(camera.center);
                    },
                  ),
                  children: [
                    TileLayer(
                      // Esri, not OpenStreetMap. OSM blocked us repeatedly,
                      // and because it answers a blocked client with a 403
                      // that still carries a valid PNG, flutter_map's
                      // fallbackUrl never fires -- the picker just showed a
                      // grey nothing. Not asking OSM is the only reliable
                      // cure. Note the {z}/{y}/{x} order; Esri's is
                      // reversed from the usual.
                      urlTemplate:
                          'https://server.arcgisonline.com/ArcGIS/rest/'
                          'services/World_Street_Map/MapServer/tile/'
                          '{z}/{y}/{x}',
                      // Identify the app rather than the library. Kept
                      // now that we are off OSM too: tile providers rate
                      // limit anonymous clients, and 'flutter_map (...)'
                      // names the library, not us.
                      userAgentPackageName: 'com.jaramarket.app',
                      // Esri has less Nigerian street detail than OSM above
                      // z16, so stop asking it for tiles it does not have
                      // and upscale instead -- blank squares look broken,
                      // a blurry street does not.
                      maxNativeZoom: 17,
                      // Must NOT be const: TileLayer writes its own
                      // User-Agent into this map with putIfAbsent, and a
                      // const map throws "Cannot modify unmodifiable map" --
                      // a red screen in debug, the grey blank in release.
                      tileProvider: NetworkTileProvider(headers: {
                        'User-Agent':
                            'JaraMarket/1.0 (+https://jaramarket.com.ng)',
                      }),
                      // Say WHY the map is blank. A tile failure otherwise
                      // renders as plain grey, which is indistinguishable
                      // from a slow connection, a stale build, or a bug --
                      // and that ambiguity has cost several rounds of
                      // guesswork already.
                      errorTileCallback: (tile, error, stack) {
                        if (!mounted || _tileError != null) return;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) {
                            setState(() => _tileError = error.toString());
                          }
                        });
                      },
                    ),
                  ],
                ),

                // The pin sits dead centre and the map moves under it, which
                // is both easier to aim with one thumb than dragging a marker
                // and impossible to lose off-screen.
                IgnorePointer(
                  child: Padding(
                    // Lift it so the point of the pin, not its middle, marks
                    // the spot the customer is looking at.
                    padding: const EdgeInsets.only(bottom: 36),
                    child: Icon(Icons.location_on,
                        size: 46, color: Colors.red.shade600),
                  ),
                ),

                if (_tileError != null)
                  Positioned(
                    top: 10,
                    left: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDECEA),
                        border: Border.all(color: const Color(0xFFE5A3A3)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Map tiles could not load.\n$_tileError',
                        style: const TextStyle(
                            fontSize: 11,
                            fontFamily: 'Poppins',
                            color: Color(0xFF8C1D18)),
                      ),
                    ),
                  ),

                // Tile providers require visible attribution.
                Positioned(
                  left: 4,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    color: Colors.white70,
                    child: const Text('Tiles © Esri',
                        style: TextStyle(fontSize: 9, color: Colors.black87)),
                  ),
                ),

                Positioned(
                  right: 12,
                  bottom: 16,
                  child: FloatingActionButton.small(
                    heroTag: 'my_location',
                    backgroundColor: Colors.white,
                    onPressed: _locating ? null : _goToMyLocation,
                    child: _locating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location, color: Colors.black87),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.place_outlined,
                        size: 18, color: Colors.black54),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _looking
                          ? const Text('Finding address…',
                              style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 12,
                                  color: Colors.black54))
                          : Text(
                              place?.displayName ?? 'Drag the map to aim',
                              style: const TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 12,
                                  color: Colors.black87),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    // NEVER disabled. The pin's coordinates are always
                    // known -- they are just the centre of the map -- and the
                    // address text is cosmetic. Blocking the only way off
                    // this screen because a NAME lookup is in flight (or
                    // stuck behind Nominatim's one-request-per-second limit)
                    // leaves the customer with a dead button and no way out.
                    onPressed: () {
                      // Always hand back the pin's own coordinates: the
                      // reverse lookup names the point, it doesn't move it.
                      final p = place;
                      final picked = OsmPlace(
                        latitude: _center.latitude,
                        longitude: _center.longitude,
                        displayName: p?.displayName ?? '',
                        road: p?.road ?? '',
                        houseNumber: p?.houseNumber ?? '',
                        suburb: p?.suburb ?? '',
                        city: p?.city ?? '',
                        lga: p?.lga ?? '',
                        state: p?.state ?? '',
                        postcode: p?.postcode ?? '',
                      );
                      // Pop through THIS route's navigator rather than
                      // Get.back(): this screen is opened from inside a
                      // bottom sheet, and Get.back() works off the global
                      // key, where an open sheet/dialog/snackbar can absorb
                      // the call and leave this screen sitting there.
                      final navigator = Navigator.of(context);
                      if (navigator.canPop()) {
                        navigator.pop(picked);
                      } else {
                        Get.back(result: picked);
                      }
                    },
                    child: const Text('Use this location',
                        style: TextStyle(
                            fontFamily: 'Poppins',
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
