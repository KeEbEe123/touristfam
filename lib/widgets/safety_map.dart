import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_osm_plugin/flutter_osm_plugin.dart';
import 'package:turf/helpers.dart';
import 'package:turf/turf.dart';

class SafetyMap extends StatefulWidget {
  const SafetyMap({
    super.key,
    this.height = 300,
    this.cornerRadius = 12,
    required this.surfaceColor,
  });

  final double height;
  final double cornerRadius;
  final Color surfaceColor;

  @override
  State<SafetyMap> createState() => _SafetyMapState();
}

class _SafetyMapState extends State<SafetyMap> {
  // 0 = Risk Zones, 1 = Tourist Points
  int tabIndex = 0;

  late final MapController _controller;
  
  // Geofencing
  GeoPoint? _userLocation; // real-time GPS location
  GeoPoint? _demoLocation;  // simulated location for demo mode
  bool _isInRiskZone = false;
  bool _isInTouristZone = false;
  String _geofenceStatus = 'Unknown';
  int _currentDemoIndex = 0;
  bool _demoMode = true; // persist demo mode for now

  // Track drawn box markers so we can remove/refresh
  final List<GeoPoint> _realBoxMarkers = [];
  final List<GeoPoint> _demoBoxMarkers = [];

  // ✅ NOT const (GeoPoint isn't const)
  static final GeoPoint _center = GeoPoint(latitude: 17.3850, longitude: 78.4867);

  // Keep track of drawn markers so we can remove/replace
  final List<GeoPoint> _currentMarkers = [];
  final List<List<GeoPoint>> _currentPolygons = [];

  // ✅ Lists are NOT const (elements are non-const GeoPoints)
  List<GeoPoint> get _riskZonePoints => [
        GeoPoint(latitude: 17.406, longitude: 78.477),
      ];

  List<GeoPoint> get _touristPoints => [
        GeoPoint(latitude: 17.360, longitude: 78.474),
        GeoPoint(latitude: 17.392, longitude: 78.486),
      ];
      
  // Geofencing polygons
  List<List<GeoPoint>> get _riskZonePolygons => [
        // Risk zone around the first point
        [
          GeoPoint(latitude: 17.400, longitude: 78.470),
          GeoPoint(latitude: 17.412, longitude: 78.470),
          GeoPoint(latitude: 17.412, longitude: 78.484),
          GeoPoint(latitude: 17.400, longitude: 78.484),
          GeoPoint(latitude: 17.400, longitude: 78.470), // Close the polygon
        ],
      ];
      
  List<List<GeoPoint>> get _touristZonePolygons => [
        // Tourist safe zone 1
        [
          GeoPoint(latitude: 17.355, longitude: 78.469),
          GeoPoint(latitude: 17.365, longitude: 78.469),
          GeoPoint(latitude: 17.365, longitude: 78.479),
          GeoPoint(latitude: 17.355, longitude: 78.479),
          GeoPoint(latitude: 17.355, longitude: 78.469),
        ],
        // Tourist safe zone 2
        [
          GeoPoint(latitude: 17.387, longitude: 78.481),
          GeoPoint(latitude: 17.397, longitude: 78.481),
          GeoPoint(latitude: 17.397, longitude: 78.491),
          GeoPoint(latitude: 17.387, longitude: 78.491),
          GeoPoint(latitude: 17.387, longitude: 78.481),
        ],
      ];

  @override
  void initState() {
    super.initState();
    _controller = MapController.withUserPosition(
      trackUserLocation: const UserTrackingOption(
        enableTracking: true,
        unFollowUser: false,
      ),
    );
    
    // Listen to user location changes for geofencing
    _controller.listenerMapLongTapping.addListener(_onMapTap);
    _controller.listenerMapSingleTapping.addListener(_onMapTap);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _controller.goToLocation(_center);
        await _controller.setZoom(zoomLevel: 12.5);
        await _applyMarkers();
        await _applyPolygons();
        await _startLocationTracking();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _controller.listenerMapLongTapping.removeListener(_onMapTap);
    _controller.listenerMapSingleTapping.removeListener(_onMapTap);
    _pollTimer?.cancel();
    // cleanup markers
    _clearMarkers(_realBoxMarkers);
    _clearMarkers(_demoBoxMarkers);
    _controller.dispose();
    super.dispose();
  }
  
  void _onMapTap() {
    if (!_demoMode) return;
    // Cycle through predefined demo locations to test geofencing
    final demoLocations = [
      _center, // Neutral location
      GeoPoint(latitude: 17.406, longitude: 78.477), // Risk zone
      GeoPoint(latitude: 17.360, longitude: 78.474), // Tourist zone 1
      GeoPoint(latitude: 17.392, longitude: 78.486), // Tourist zone 2
    ];
    
    // Get next demo location (cycle through them)
    final testLocation = demoLocations[_currentDemoIndex % demoLocations.length];
    _currentDemoIndex++;
    
    debugPrint('Testing geofencing at: ${testLocation.latitude}, ${testLocation.longitude}');
    _setDemoLocation(testLocation);
  }
  
  Timer? _pollTimer;
  Future<void> _startLocationTracking() async {
    try {
      final location = await _controller.myLocation();
      if (location != null) {
        _setRealLocation(location);
      }
    } catch (e) {
      debugPrint('Error starting location tracking: $e');
    }
    // Start polling GPS every 3 seconds to keep box around real-time location
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        final loc = await _controller.myLocation();
        if (loc != null) {
          _setRealLocation(loc);
        }
      } catch (_) {}
    });
  }
  
  void _setRealLocation(GeoPoint location) {
    setState(() {
      _userLocation = location;
    });
    // Draw lines (box) around real-time location
    _drawLocationBox(location, color: Colors.cyanAccent, tracker: _realBoxMarkers);
  }

  void _setDemoLocation(GeoPoint location) {
    setState(() {
      _demoLocation = location;
    });
    _checkGeofencing(location); // geofence status follows demo location
    _drawLocationBox(location, color: Colors.amberAccent, tracker: _demoBoxMarkers);
  }
  
  void _checkGeofencing(GeoPoint userLocation) {
    // Check risk zones using Turf.js geofencing
    bool inRiskZone = false;
    try {
      final userPosition = Position(userLocation.longitude, userLocation.latitude);
      for (final polygonPoints in _riskZonePolygons) {
        final polygon = _createTurfPolygon(polygonPoints);
        if (booleanPointInPolygon(userPosition, polygon)) {
          inRiskZone = true;
          break;
        }
      }
    } catch (e) {
      // Fallback to simple geometric check
      debugPrint('Turf geofencing error: $e, using fallback');
      for (final polygonPoints in _riskZonePolygons) {
        if (_isPointInPolygon(userLocation, polygonPoints)) {
          inRiskZone = true;
          break;
        }
      }
    }
    
    // Check tourist zones
    bool inTouristZone = false;
    try {
      final userPosition = Position(userLocation.longitude, userLocation.latitude);
      for (final polygonPoints in _touristZonePolygons) {
        final polygon = _createTurfPolygon(polygonPoints);
        if (booleanPointInPolygon(userPosition, polygon)) {
          inTouristZone = true;
          break;
        }
      }
    } catch (e) {
      // Fallback to simple geometric check
      debugPrint('Turf geofencing error: $e, using fallback');
      for (final polygonPoints in _touristZonePolygons) {
        if (_isPointInPolygon(userLocation, polygonPoints)) {
          inTouristZone = true;
          break;
        }
      }
    }
    
    setState(() {
      _isInRiskZone = inRiskZone;
      _isInTouristZone = inTouristZone;
      if (inRiskZone) {
        _geofenceStatus = 'DANGER: In Risk Zone!';
      } else if (inTouristZone) {
        _geofenceStatus = 'SAFE: In Tourist Zone';
      } else {
        _geofenceStatus = 'NEUTRAL: Outside zones';
      }
    });
    
    // Log geofence status
    debugPrint('Geofence Status: $_geofenceStatus');
  }
  
  Feature<Polygon> _createTurfPolygon(List<GeoPoint> points) {
    final coordinates = points.map((p) => Position(p.longitude, p.latitude)).toList();
    return Feature<Polygon>(
      geometry: Polygon(coordinates: [coordinates]),
    );
  }
  
  // Draw a small square "line" box around the given location by placing dense markers along edges
  Future<void> _drawLocationBox(GeoPoint center, {required Color color, required List<GeoPoint> tracker}) async {
    // clear previous markers for this box
    await _clearMarkers(tracker);

    // approximate 40m half-extent box around center
    final double dLat = 40 / 111111; // ~ meters to degrees
    final double radLat = center.latitude * math.pi / 180.0;
    final double metersPerDegLon = 111111 * math.cos(radLat);
    final double dLon = 40 / metersPerDegLon;

    final topLeft = GeoPoint(latitude: center.latitude + dLat, longitude: center.longitude - dLon);
    final topRight = GeoPoint(latitude: center.latitude + dLat, longitude: center.longitude + dLon);
    final bottomLeft = GeoPoint(latitude: center.latitude - dLat, longitude: center.longitude - dLon);
    final bottomRight = GeoPoint(latitude: center.latitude - dLat, longitude: center.longitude + dLon);

    final points = <GeoPoint>[];
    void addEdge(GeoPoint a, GeoPoint b, int segments) {
      for (int i = 0; i <= segments; i++) {
        final t = i / segments;
        points.add(
          GeoPoint(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t,
          ),
        );
      }
    }

    const segments = 12;
    addEdge(topLeft, topRight, segments);
    addEdge(topRight, bottomRight, segments);
    addEdge(bottomRight, bottomLeft, segments);
    addEdge(bottomLeft, topLeft, segments);

    for (final p in points) {
      tracker.add(p);
      try {
        await _controller.addMarker(
          p,
          markerIcon: MarkerIcon(
            icon: Icon(Icons.crop_square, size: 6, color: color),
          ),
        );
      } catch (_) {}
    }
  }

  Future<void> _clearMarkers(List<GeoPoint> list) async {
    for (final p in list) {
      try {
        await _controller.removeMarker(p);
      } catch (_) {}
    }
    list.clear();
  }
  
  // Fallback point-in-polygon algorithm (ray casting)
  bool _isPointInPolygon(GeoPoint point, List<GeoPoint> polygon) {
    bool inside = false;
    int j = polygon.length - 1;
    
    for (int i = 0; i < polygon.length; i++) {
      final xi = polygon[i].latitude;
      final yi = polygon[i].longitude;
      final xj = polygon[j].latitude;
      final yj = polygon[j].longitude;
      
      if (((yi > point.longitude) != (yj > point.longitude)) &&
          (point.latitude < (xj - xi) * (point.longitude - yi) / (yj - yi) + xi)) {
        inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  Future<void> _applyMarkers() async {
    // remove old
    for (final p in _currentMarkers) {
      try {
        await _controller.removeMarker(p);
      } catch (_) {}
    }
    _currentMarkers.clear();

    final points = tabIndex == 0 ? _riskZonePoints : _touristPoints;

    for (final p in points) {
      _currentMarkers.add(p);
      await _controller.addMarker(
        p,
        markerIcon: MarkerIcon(
          icon: Icon(
            tabIndex == 0 ? Icons.warning_amber : Icons.location_on,
            size: 32,
            color: Colors.black87,
          ),
        ),
      );
    }
  }
  
  Future<void> _applyPolygons() async {
    // Remove old polygon markers
    for (final polygonPoints in _currentPolygons) {
      for (final point in polygonPoints) {
        try {
          await _controller.removeMarker(point);
        } catch (_) {}
      }
    }
    _currentPolygons.clear();

    final polygons = tabIndex == 0 ? _riskZonePolygons : _touristZonePolygons;
    final markerColor = tabIndex == 0 ? Colors.red : Colors.green;
    final icon = tabIndex == 0 ? Icons.warning_outlined : Icons.shield_outlined;

    for (final polygonPoints in polygons) {
      _currentPolygons.add(polygonPoints);
      // Add corner markers to show the geofence boundaries
      for (int i = 0; i < polygonPoints.length - 1; i++) {
        final point = polygonPoints[i];
        try {
          await _controller.addMarker(
            point,
            markerIcon: MarkerIcon(
              icon: Icon(
                icon,
                size: 16,
                color: markerColor,
              ),
            ),
          );
        } catch (e) {
          debugPrint('Error adding polygon marker: $e');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: widget.surfaceColor,
        borderRadius: BorderRadius.circular(widget.cornerRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(widget.cornerRadius),
            child: OSMFlutter(
              controller: _controller,
              osmOption: OSMOption(
                enableRotationByGesture: true,
                showZoomController: false,
                userTrackingOption: const UserTrackingOption(
                  enableTracking: true,
                  unFollowUser: false,
                ),
                zoomOption: const ZoomOption(
                  initZoom: 12.5,
                  minZoomLevel: 2,
                  maxZoomLevel: 18,
                  stepZoom: 1.0,
                ),
                userLocationMarker: UserLocationMaker(
                  personMarker: MarkerIcon(
                    icon: Icon(Icons.person_pin_circle, color: Colors.red, size: 48),
                  ),
                  directionArrowMarker: MarkerIcon(
                    icon: Icon(Icons.navigation, color: Colors.blue, size: 36),
                  ),
                ),
              ),
              mapIsLoading: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.near_me, size: 40, color: Colors.grey),
                    SizedBox(height: 10),
                    Text(
                      'Safety Map Loading...', 
                      style: TextStyle(fontSize: 12, color: Colors.grey)
                    ),
                    SizedBox(height: 4),
                    Text(
                      'सुरक्षा मानचित्र लोड हो रहा है...', 
                      style: TextStyle(fontSize: 12, color: Colors.grey)
                    ),
                    SizedBox(height: 10),
                    CircularProgressIndicator(strokeWidth: 2),
                  ],
                ),
              ),
            ),
          ),

          // Tabs
          Positioned(
            top: 10,
            left: 10,
            child: Row(
              children: [
                _ChipTab(
                  label: 'Risk Zones',
                  selected: tabIndex == 0,
                  onTap: () async {
                    setState(() => tabIndex = 0);
                    await _applyMarkers();
                    await _applyPolygons();
                  },
                ),
                const SizedBox(width: 8),
                _ChipTab(
                  label: 'Tourist Points',
                  selected: tabIndex == 1,
                  onTap: () async {
                    setState(() => tabIndex = 1);
                    await _applyMarkers();
                    await _applyPolygons();
                  },
                ),
              ],
            ),
          ),
          
          // Demo Instructions
          Positioned(
            top: 60,
            right: 10,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Tap map to cycle\nthrough test zones',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          
          // Geofence Status (Demo mode status)
          Positioned(
            bottom: 10,
            left: 10,
            right: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _isInRiskZone 
                    ? Colors.red.withOpacity(0.9)
                    : _isInTouristZone 
                        ? Colors.green.withOpacity(0.9)
                        : Colors.grey.withOpacity(0.9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isInRiskZone 
                        ? Icons.warning 
                        : _isInTouristZone 
                            ? Icons.check_circle 
                            : Icons.location_on,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _demoMode ? 'DEMO • ' + _geofenceStatus : _geofenceStatus,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_userLocation != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${_userLocation!.latitude.toStringAsFixed(4)},${_userLocation!.longitude.toStringAsFixed(4)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

        ],
      ),
    );
  }
}

class _ChipTab extends StatelessWidget {
  const _ChipTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.black.withOpacity(0.75) : Colors.black26,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: selected ? Colors.white : Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
