import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/theme/theme_notifier.dart';
import 'package:naqledriver/core/routes/app_routes.dart';
import 'package:naqledriver/core/services/notification_service.dart';
import 'package:naqledriver/core/providers/language_provider.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import '../../data/models/order_model.dart';
import 'order_details_screen.dart';
import 'active_trip_screen.dart';
import 'ratings_screen.dart';
import 'wallet_screen.dart';
import 'order_history_screen.dart';
import 'referral_screen.dart';
import 'bank_info_screen.dart';
import 'support_screen.dart';
import '../../../../notifications_list.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with TickerProviderStateMixin {
  GoogleMapController? _mapController;
  Position? _currentPosition;
  Set<Marker> _markers = {};
  Set<Polygon> _heatPolygons = {};
  bool _isOnline = false;
  bool _isDataLoaded = false; 
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final NumberFormat _currencyFormat = NumberFormat('#,##0.00', 'en_US');

  String _driverName = '';
  String _profileImageUrl = '';
  double _rating = 0.0;
  double _walletBalance = 0.0;
  String _serviceScope = 'internal';

  List<String> _selectedCategories = [];
  double _maxAllowedPrice = 0.0;
  List<Map<String, dynamic>> _allVehicleTypes = [];
  bool _isLoadingTypes = true;

  late AnimationController _pulseController;
  late AnimationController _notifPulseController;

  Timer? _onlineTimer;
  int _secondsOnline = 0;

  Stream<QuerySnapshot>? _ordersStream;
  StreamSubscription<QuerySnapshot>? _ordersSubscription;
  StreamSubscription<Position>? _positionStreamSubscription;
  StreamSubscription<DocumentSnapshot>? _driverSubscription;
  StreamSubscription<QuerySnapshot>? _ratingsSubscription;

  final Set<String> _notifiedOrderIds = {};
  String? _currentlyAcceptedOrderId; 

  @override
  void initState() {
    super.initState();
    _requestNotificationPermission();
    _initOrdersStream();
    _determinePosition();
    _loadDriverData();
    _listenToRatings();
    _fetchVehicleTypes();
    _listenToApprovalStatus();
    _listenToDemandHeatMap();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _notifPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
  }

  Future<void> _requestNotificationPermission() async {
    await NotificationService.requestPermission();
  }

  void _initOrdersStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _ordersStream = FirebaseFirestore.instance.collection('orders')
          .where(Filter.or(
        Filter('status', isEqualTo: 'new'),
        Filter('driverId', isEqualTo: uid),
      ))
          .snapshots();

      _ordersSubscription?.cancel();
      _ordersSubscription = _ordersStream!.listen((snapshot) {
        if (!_isOnline) return;

        if (_currentlyAcceptedOrderId != null) {
          bool stillActive = false;
          for (var doc in snapshot.docs) {
            if (doc.id == _currentlyAcceptedOrderId) {
              final data = doc.data() as Map<String, dynamic>;
              final status = data['status'];
              if (status != 'cancelled' && status != 'completed') {
                stillActive = true;
              } else if (status == 'cancelled') {
                _handleOrderCancellation();
              }
              break;
            }
          }
          if (!stillActive) _currentlyAcceptedOrderId = null;
        }

        bool hasActiveOrder = snapshot.docs.any((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final status = data['status'];
          bool isActive = data['driverId'] == uid &&
              status != 'new' &&
              status != 'completed' &&
              status != 'cancelled';
          
          if (isActive) {
            _currentlyAcceptedOrderId = doc.id;
          }
          return isActive;
        });

        if (hasActiveOrder) {
          NotificationService.stopOrderSound();
          return;
        }

        bool hasNewOrderMatch = false;
        for (var doc in snapshot.docs) {
          final data = doc.data() as Map<String, dynamic>;
          if (data['status'] == 'new') {
            final String vehicleName = data['vehicleName'] ?? '';
            final String transportType = data['transportType'] ?? 'internal';

            bool categoryMatch = _selectedCategories.contains(vehicleName);
            bool scopeMatch = _serviceScope == 'all' || transportType == _serviceScope;

            if (categoryMatch && scopeMatch) {
              if (!_notifiedOrderIds.contains(doc.id)) {
                hasNewOrderMatch = true;
                _notifiedOrderIds.add(doc.id);
              }
            }
          }
        }

        if (hasNewOrderMatch) {
          NotificationService.startOrderSound();
        } else if (snapshot.docs.where((d) => (d.data() as Map)['status'] == 'new').isEmpty) {
          NotificationService.stopOrderSound();
        }
      });
    }
  }

  void _handleOrderCancellation() {
    _currentlyAcceptedOrderId = null;
    NotificationService.stopOrderSound();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.translate('order_cancelled_msg'), 
            textAlign: TextAlign.center, 
            style: GoogleFonts.cairo(fontWeight: FontWeight.bold)
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _notifPulseController.dispose();
    _onlineTimer?.cancel();
    _ordersSubscription?.cancel();
    _positionStreamSubscription?.cancel();
    _driverSubscription?.cancel();
    _ratingsSubscription?.cancel();
    NotificationService.stopOrderSound();
    NotificationService.clearOnlineStatusNotification();
    super.dispose();
  }

  void _startOnlineTimer() {
    _onlineTimer?.cancel();
    _secondsOnline = 0;
    _onlineTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() => _secondsOnline++);
    });
  }

  void _stopOnlineTimer() {
    _onlineTimer?.cancel();
    _secondsOnline = 0;
    _notifiedOrderIds.clear();
    NotificationService.stopOrderSound();
  }

  String _formatDuration(int totalSeconds) {
    int hours = totalSeconds ~/ 3600;
    int minutes = (totalSeconds % 3600) ~/ 60;
    int seconds = totalSeconds % 60;
    return "${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}";
  }

  Future<void> _fetchVehicleTypes() async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection('vehicle_types').get();
      if (mounted) {
        setState(() {
          _allVehicleTypes = snapshot.docs.map((doc) => {
            'id': doc.id,
            ...doc.data(),
          }).toList();
          _isLoadingTypes = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingTypes = false);
    }
  }

  void _listenToApprovalStatus() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      FirebaseFirestore.instance.collection('drivers').doc(uid).snapshots().listen((doc) {
        if (doc.exists) {
          final data = doc.data() as Map<String, dynamic>;
          if (data['isApproved'] == false) {
            if (mounted) context.go(AppRoutes.pending);
          }
        }
      });
    }
  }

  void _listenToDemandHeatMap() {
    FirebaseFirestore.instance.collection('orders').where('status', isEqualTo: 'new').snapshots().listen((snapshot) {
      _calculateHeatMap(snapshot.docs);
    });
  }

  void _calculateHeatMap(List<QueryDocumentSnapshot> docs) {
    Map<String, int> regionCounts = {};
    const double gridSize = 0.01;

    for (var doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final pickups = data['pickupLocations'] as List?;
      if (pickups != null && pickups.isNotEmpty) {
        double lat = pickups.first['lat'];
        double lng = pickups.first['lng'];
        String gridId = "${(lat / gridSize).floor()}_${(lng / gridSize).floor()}";
        regionCounts[gridId] = (regionCounts[gridId] ?? 0) + 1;
      }
    }

    Set<Polygon> newPolygons = {};
    regionCounts.forEach((gridId, count) {
      if (count > 0) {
        List<String> parts = gridId.split('_');
        double latBase = double.parse(parts[0]) * gridSize;
        double lngBase = double.parse(parts[1]) * gridSize;
        Color color = count > 3 ? Colors.red.withOpacity(0.3) : Colors.orange.withOpacity(0.2);

        newPolygons.add(Polygon(
          polygonId: PolygonId(gridId),
          points: [
            LatLng(latBase, lngBase),
            LatLng(latBase + gridSize, lngBase),
            LatLng(latBase + gridSize, lngBase + gridSize),
            LatLng(latBase, lngBase + gridSize),
          ],
          strokeWidth: 1,
          strokeColor: color.withOpacity(0.5),
          fillColor: color,
        ));
      }
    });

    if (mounted) setState(() => _heatPolygons = newPolygons);
  }

  Future<void> _loadDriverData() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _driverSubscription?.cancel();
      _driverSubscription = FirebaseFirestore.instance.collection('drivers').doc(uid).snapshots().listen((doc) {
        if (doc.exists && mounted) {
          final data = doc.data()!;
          setState(() {
            bool oldStatus = _isOnline;
            _isOnline = data['isOnline'] ?? false;

            if (_isOnline && !oldStatus) {
              _startOnlineTimer();
              _startLocationTracking();
              NotificationService.showOnlineStatusNotification();
            } else if (!_isOnline && oldStatus) {
              _stopOnlineTimer();
              _stopLocationTracking();
              NotificationService.clearOnlineStatusNotification();
            }

            _driverName = data['fullName'] ?? (Localizations.localeOf(context).languageCode == 'ar' ? 'سائق نقلي' : 'Naqle Driver');
            _profileImageUrl = (data['images'] as Map<String, dynamic>?)?['profile'] ?? '';
            _walletBalance = (data['walletBalance'] as num? ?? 0.0).toDouble();
            _serviceScope = data['serviceScope'] ?? 'internal';
            _selectedCategories = List<String>.from(data['selectedCategories'] ?? []);
            _isDataLoaded = true; 
            
            final activeTypeMap = data['activeVehicleType'] as Map<String, dynamic>?;
            if (activeTypeMap != null) {
              _maxAllowedPrice = (activeTypeMap['base_price'] ?? 0.0).toDouble();
              
              if (_selectedCategories.isEmpty && activeTypeMap['name'] != null) {
                _selectedCategories = [activeTypeMap['name']];
                _updateSelectedCategories(_selectedCategories);
              }
            }
          });
        }
      });
    }
  }

  void _listenToRatings() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _ratingsSubscription?.cancel();
      _ratingsSubscription = FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .collection('ratings')
          .snapshots()
          .listen((snapshot) {
        if (snapshot.docs.isNotEmpty && mounted) {
          double total = 0;
          for (var doc in snapshot.docs) {
            total += (doc.data()['rating'] ?? 0).toDouble();
          }
          setState(() {
            _rating = total / snapshot.docs.length;
          });
        }
      });
    }
  }

  void _startLocationTracking() async {
    _positionStreamSubscription?.cancel();

    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }

    if (permission == LocationPermission.deniedForever) return;

    const LocationSettings locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );

    _positionStreamSubscription = Geolocator.getPositionStream(locationSettings: locationSettings).listen(
            (Position position) {
          _updateDriverLocationInFirestore(position);
          if (mounted) {
            setState(() {
              _currentPosition = position;
            });
          }
        }
    );
  }

  void _stopLocationTracking() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
  }

  Future<void> _updateDriverLocationInFirestore(Position position) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && _isOnline) {
      await FirebaseFirestore.instance.collection('drivers').doc(uid).update({
        'lat': position.latitude,
        'lng': position.longitude,
        'lastLocationUpdate': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> _updateSelectedCategories(List<String> categories) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      await FirebaseFirestore.instance.collection('drivers').doc(uid).update({
        'selectedCategories': categories,
      });
    }
  }

  void _showMultiCategoryPicker() {
    final availableTypes = _allVehicleTypes.where((type) {
      final typePrice = (type['base_price'] ?? 0).toDouble();
      if (_maxAllowedPrice <= 0) return true;
      return typePrice <= _maxAllowedPrice;
    }).toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(25))),
      builder: (context) {
        return StatefulBuilder(
            builder: (context, setModalState) {
              return Container(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.translate('vehicle_categories'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 20)),
                    const SizedBox(height: 8),
                    Text(context.translate('category_desc'), style: GoogleFonts.almarai(fontSize: 13, color: Colors.grey)),
                    const Divider(height: 32),
                    if (_isLoadingTypes) const CircularProgressIndicator(),
                    if (!_isLoadingTypes && availableTypes.isEmpty)
                      Text(context.translate('no_categories_available'), style: GoogleFonts.almarai(color: Colors.red)),
                    ...availableTypes.map((type) {
                      final String name = type['name'] ?? '...';
                      final bool isSelected = _selectedCategories.contains(name);
                      return CheckboxListTile(
                        activeColor: AppTheme.primaryColor,
                        title: Text(name, style: GoogleFonts.almarai(fontWeight: FontWeight.w600)),
                        secondary: type['icon'] != null
                            ? Image.network(type['icon'], width: 35, height: 35, errorBuilder: (_, __, ___) => const Icon(Icons.drive_eta))
                            : const Icon(Icons.drive_eta),
                        value: isSelected,
                        onChanged: (bool? value) {
                          setModalState(() {
                            if (value == true) {
                              if (!_selectedCategories.contains(name)) _selectedCategories.add(name);
                            } else {
                              if (_selectedCategories.length > 1) {
                                _selectedCategories.remove(name);
                              }
                            }
                          });
                          _updateSelectedCategories(_selectedCategories);
                          setState(() {});
                        },
                      );
                    }).toList(),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
                      child: Text(context.translate('save_changes')),
                    ),
                  ],
                ),
              );
            }
        );
      },
    );
  }

  Future<void> _toggleOnlineStatus(bool value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      await FirebaseFirestore.instance.collection('drivers').doc(uid).update({
        'isOnline': value,
        'lastStatusUpdate': FieldValue.serverTimestamp(),
      });

      if (value) {
        _startLocationTracking();
        NotificationService.showOnlineStatusNotification();
      } else {
        _stopLocationTracking();
        NotificationService.clearOnlineStatusNotification();
      }
    }
  }

  Future<void> _determinePosition() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }
    Position position = await Geolocator.getCurrentPosition();
    setState(() => _currentPosition = position);
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(CameraPosition(target: LatLng(position.latitude, position.longitude), zoom: 15)),
    );
  }

  void _recenterToMyPosition() {
    if (_currentPosition != null) {
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(CameraPosition(target: LatLng(_currentPosition!.latitude, _currentPosition!.longitude), zoom: 15)),
      );
    }
  }

  void _applyMapTheme(bool isDark) {
    if (_mapController != null) {
      _mapController!.setMapStyle(isDark ? _darkMapStyle : null);
    }
  }

  static const String _darkMapStyle = '''
[
  { "elementType": "geometry", "stylers": [{"color": "#242f3e"}] },
  { "elementType": "labels.text.fill", "stylers": [{"color": "#746855"}] },
  { "elementType": "labels.text.stroke", "stylers": [{"color": "#242f3e"}] },
  { "featureType": "administrative.locality", "elementType": "labels.text.fill", "stylers": [{"color": "#d59563"}] },
  { "featureType": "poi", "elementType": "labels.text.fill", "stylers": [{"color": "#d59563"}] },
  { "featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#263c3f"}] },
  { "featureType": "poi.park", "elementType": "labels.text.fill", "stylers": [{"color": "#6b9a76"}] },
  { "featureType": "road", "elementType": "geometry", "stylers": [{"color": "#38414e"}] },
  { "featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#212a37"}] },
  { "featureType": "road.highway", "elementType": "geometry", "stylers": [{"color": "#746855"}] },
  { "featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#1f2835"}] },
  { "featureType": "road.highway", "elementType": "labels.text.fill", "stylers": [{"color": "#f3d19c"}] },
  { "featureType": "transit", "elementType": "geometry", "stylers": [{"color": "#2f3948"}] },
  { "featureType": "transit.station", "elementType": "labels.text.fill", "stylers": [{"color": "#d59563"}] },
  { "featureType": "water", "elementType": "geometry", "stylers": [{"color": "#17263c"}] },
  { "featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#515c6d"}] },
  { "featureType": "water", "elementType": "labels.text.stroke", "stylers": [{"color": "#17263c"}] }
]
''';

  @override
  Widget build(BuildContext context) {
    final themeNotifier = Provider.of<ThemeNotifier>(context);
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (!_isDataLoaded) {
      return Scaffold(
        backgroundColor: AppTheme.primaryColor,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppTheme.accentColor),
              const SizedBox(height: 24),
              Text(
                context.translate('loading_driver_data'), 
                style: GoogleFonts.cairo(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        title: Text(context.translate('dashboard'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        leading: IconButton(icon: const Icon(Icons.menu), onPressed: () => _scaffoldKey.currentState?.openDrawer()),
        actions: [
          if (uid != null)
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('notifications')
                  .where('target', whereIn: [uid, 'all', 'drivers_topic', 'Driver', 'Driver_$uid'])
                  .snapshots(),
              builder: (context, snapshot) {
                return FutureBuilder<SharedPreferences>(
                    future: SharedPreferences.getInstance(),
                    builder: (context, prefsSnapshot) {
                      bool hasUnread = false;
                      if (snapshot.hasData && prefsSnapshot.hasData) {
                        final readIds = prefsSnapshot.data!.getStringList('read_notifications') ?? [];
                        for (var doc in snapshot.data!.docs) {
                          final data = doc.data() as Map<String, dynamic>;
                          final msgId = data['messageId'] ?? doc.id;
                          if (!readIds.contains(msgId)) {
                            hasUnread = true;
                            break;
                          }
                        }
                      }

                      if (hasUnread) {
                        _notifPulseController.repeat(reverse: true);
                      } else {
                        _notifPulseController.stop();
                      }

                      return AnimatedBuilder(
                          animation: _notifPulseController,
                          builder: (context, child) {
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    hasUnread ? Icons.notifications_active : Icons.notifications_none,
                                    color: hasUnread
                                        ? Color.lerp(Colors.white, Colors.orangeAccent, _notifPulseController.value)
                                        : Colors.white,
                                  ),
                                  onPressed: () {
                                    Navigator.push(context, MaterialPageRoute(builder: (context) => const NotificationsListScreen())).then((_) {
                                      if (mounted) setState(() {});
                                    });
                                  },
                                ),
                                if (hasUnread)
                                  Positioned(
                                    right: 12,
                                    top: 12,
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                          color: Colors.red,
                                          borderRadius: BorderRadius.circular(10),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.red.withOpacity(0.5),
                                              blurRadius: 4 * _notifPulseController.value,
                                              spreadRadius: 2 * _notifPulseController.value,
                                            )
                                          ]
                                      ),
                                      constraints: const BoxConstraints(minWidth: 10, minHeight: 10),
                                    ),
                                  ),
                              ],
                            );
                          }
                      );
                    }
                );
              },
            ),
          IconButton(
            icon: Icon(themeNotifier.isDarkMode ? Icons.wb_sunny : Icons.nightlight_round),
            onPressed: () {
              themeNotifier.toggleTheme();
              _applyMapTheme(themeNotifier.isDarkMode);
            },
          ),
        ],
      ),
      drawer: _buildDrawer(),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: const CameraPosition(target: LatLng(24.7136, 46.6753), zoom: 15),
            onMapCreated: (controller) {
              _mapController = controller;
              _applyMapTheme(themeNotifier.isDarkMode);
            },
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            markers: _markers,
            polygons: _heatPolygons,
            padding: const EdgeInsets.only(bottom: 380),
          ),
          _buildOnlineStatusOverlay(),
          _buildOrdersStream(),
          Positioned(
            left: 16,
            bottom: 390,
            child: FloatingActionButton(
              mini: true,
              backgroundColor: Colors.white,
              onPressed: _recenterToMyPosition,
              child: const Icon(Icons.my_location, color: AppTheme.primaryColor),
            ),
          ),
        ],
      ),
    );
  }

  void _showLogoutConfirmation() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(context.translate('logout'), textAlign: TextAlign.right, style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
          content: Text(context.translate('logout_confirm'), textAlign: TextAlign.right, style: GoogleFonts.almarai()),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.translate('cancel'), style: GoogleFonts.cairo(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () async {
                final uid = FirebaseAuth.instance.currentUser?.uid;
                if (uid != null) {
                  await FirebaseFirestore.instance.collection('drivers').doc(uid).update({
                    'isOnline': false,
                    'lastStatusUpdate': FieldValue.serverTimestamp(),
                  });
                }
                
                NotificationService.clearOnlineStatusNotification();
                
                _stopLocationTracking();
                _stopOnlineTimer();
                
                Navigator.pop(context); 
                
                await FirebaseAuth.instance.signOut();
                if (mounted) context.go(AppRoutes.login);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(context.translate('confirm_logout'), style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDrawer() {
    final languageProvider = Provider.of<LanguageProvider>(context);

    return Drawer(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.only(top: 40, bottom: 20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppTheme.primaryColor,
                  Color(0xFF283593),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            width: double.infinity,
            child: Column(
              children: [
                CircleAvatar(
                  radius: 40, backgroundColor: Colors.white,
                  backgroundImage: _profileImageUrl.isNotEmpty ? NetworkImage(_profileImageUrl) : null,
                  child: _profileImageUrl.isEmpty ? const Icon(Icons.person, color: AppTheme.primaryColor, size: 40) : null,
                ),
                const SizedBox(height: 12),
                Text(_driverName, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.star, color: Colors.amber, size: 16),
                    const SizedBox(width: 4),
                    Text(_rating.toStringAsFixed(1), style: GoogleFonts.almarai(fontSize: 14, color: Colors.white)),
                  ],
                ),
                Text(FirebaseAuth.instance.currentUser?.phoneNumber ?? '', style: GoogleFonts.almarai(fontSize: 12, color: Colors.white70)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(10)),
                  child: Text('${context.translate('wallet')}: ${_currencyFormat.format(_walletBalance)} ${context.translate('sar')}', style: GoogleFonts.almarai(fontSize: 12, color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                ListTile(
                    leading: const Icon(Icons.playlist_add_check),
                    title: Text(context.translate('vehicle_categories'), style: GoogleFonts.almarai()),
                    subtitle: Text(_selectedCategories.isEmpty ? '...' : _selectedCategories.join(Localizations.localeOf(context).languageCode == 'ar' ? '، ' : ', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.almarai(fontSize: 11, color: AppTheme.accentColor)),
                    onTap: _showMultiCategoryPicker
                ),
                ListTile(
                    leading: const Icon(Icons.star_outline),
                    title: Text(context.translate('ratings'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const RatingsScreen()));
                    }
                ),
                ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text(context.translate('wallet'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const WalletScreen()));
                    }
                ),
                ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(context.translate('history'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const OrderHistoryScreen()));
                    }
                ),
                ListTile(
                    leading: const Icon(Icons.account_balance),
                    title: Text(context.translate('bank_info'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const BankInfoScreen()));
                    }
                ),
                ListTile(
                    leading: const Icon(Icons.support_agent),
                    title: Text(context.translate('support'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const SupportScreen()));
                    }
                ),
                ListTile(
                    leading: const Icon(Icons.card_giftcard),
                    title: Text(context.translate('referral_program'), style: GoogleFonts.almarai()),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(context, MaterialPageRoute(builder: (context) => const ReferralScreen()));
                    }
                ),
                const Divider(),
                ListTile(
                    leading: const Icon(Icons.language, color: Colors.blue),
                    title: Text(context.translate('change_language'), style: GoogleFonts.almarai(color: Colors.blue, fontWeight: FontWeight.bold)),
                    onTap: () {
                      Locale newLocale = languageProvider.appLocale.languageCode == 'ar' 
                          ? const Locale('en') 
                          : const Locale('ar');
                      languageProvider.changeLanguage(newLocale);
                    }
                ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: Text(context.translate('logout'), style: GoogleFonts.almarai(color: Colors.red)),
            onTap: _showLogoutConfirmation,
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildOnlineStatusOverlay() {
    return Positioned(
      top: 20,
      left: 20,
      right: 20,
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _rating.toStringAsFixed(1),
                  style: GoogleFonts.cairo(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.star, color: Colors.amber, size: 20),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              elevation: 8,
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                        _isOnline ? context.translate('you_are_online') : context.translate('you_are_offline'),
                        style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: _isOnline ? Colors.green : Colors.red)
                    ),
                    Switch(
                        value: _isOnline,
                        activeColor: Colors.green,
                        onChanged: _toggleOnlineStatus
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!_isOnline || _selectedCategories.isEmpty) {
      return Positioned(
        bottom: 40, left: 20, right: 20,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: AppTheme.primaryColor,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [const BoxShadow(color: Colors.black26, blurRadius: 10)]
          ),
          child: Text(
              !_isOnline ? context.translate('activate_online_msg') : context.translate('select_category_msg'),
              textAlign: TextAlign.center,
              style: GoogleFonts.almarai(fontWeight: FontWeight.bold, color: Colors.white)
          ),
        ),
      );
    }

    if (_ordersStream == null) _initOrdersStream();

    return StreamBuilder<QuerySnapshot>(
      stream: _ordersStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return _buildWaitingArea();
        }

        if (snapshot.hasError) {
          return Positioned(
            bottom: 40, left: 20, right: 20,
            child: Container(
              padding: const EdgeInsets.all(12),
              color: Colors.red.withOpacity(0.8),
              child: Text('Error: ${snapshot.error}', style: const TextStyle(color: Colors.white, fontSize: 10)),
            ),
          );
        }

        if (!snapshot.hasData) return _buildWaitingArea();

        final allDocs = snapshot.data!.docs;
        
        final activeOrderDoc = allDocs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final status = data['status'];
          return data['driverId'] == uid &&
              status != 'new' &&
              status != 'completed' &&
              status != 'cancelled';
        }).toList();

        List<OrderModel> newOrders = [];
        
        if (activeOrderDoc.isEmpty) {
          newOrders = allDocs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            if (data['status'] != 'new') return false;
            OrderModel order = OrderModel.fromFirestore(doc);
            bool isCategoryMatch = _selectedCategories.contains(order.vehicleName);
            if (!isCategoryMatch) return false;
            if (_serviceScope == 'internal' && order.transportType != 'internal') return false;
            if (order.createdAt == null) return true;
            final diff = DateTime.now().difference(order.createdAt!);
            return diff.inMinutes < 10;
          }).map((doc) => OrderModel.fromFirestore(doc)).toList();

          if (_currentPosition != null && newOrders.isNotEmpty) {
            newOrders.sort((a, b) {
              double distA = Geolocator.distanceBetween(
                  _currentPosition!.latitude,
                  _currentPosition!.longitude,
                  a.pickupLocations.first.lat,
                  a.pickupLocations.first.lng
              );
              double distB = Geolocator.distanceBetween(
                  _currentPosition!.latitude,
                  _currentPosition!.longitude,
                  b.pickupLocations.first.lat,
                  b.pickupLocations.first.lng
              );
              return distA.compareTo(distB);
            });
          }
        }

        WidgetsBinding.instance.addPostFrameCallback((_) => _updateMarkers(newOrders));

        if (activeOrderDoc.isEmpty && newOrders.isEmpty) {
          return _buildWaitingArea();
        }

        return Positioned(
          bottom: 20, left: 0, right: 0, height: 380,
          child: PageView.builder(
            itemCount: activeOrderDoc.isNotEmpty ? activeOrderDoc.length : newOrders.length,
            controller: PageController(viewportFraction: 0.95),
            itemBuilder: (context, index) {
              if (activeOrderDoc.isNotEmpty) {
                return _buildActiveOrderCard(OrderModel.fromFirestore(activeOrderDoc[index]));
              }
              return _buildOrderCard(newOrders[index]);
            },
          ),
        );
      },
    );
  }

  Widget _buildWaitingArea() {
    return Positioned(
      bottom: 40, left: 20, right: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isOnline)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timer_outlined, color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    _formatDuration(_secondsOnline),
                    style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
            ),
          _buildWaitingForOrdersCard(),
        ],
      ),
    );
  }

  Widget _buildWaitingForOrdersCard() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 15, offset: const Offset(0, 5))
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return Container(
                    width: 12, height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.greenAccent.withOpacity(1.0 - _pulseController.value * 0.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.greenAccent.withOpacity(0.5),
                          blurRadius: 10 * _pulseController.value,
                          spreadRadius: 5 * _pulseController.value,
                        )
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              Text(
                context.translate('waiting_for_orders'),
                style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.translate('standby_msg'),
            textAlign: TextAlign.center,
            style: GoogleFonts.almarai(fontSize: 12, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  void _updateMarkers(List<OrderModel> orders) {
    Set<Marker> newMarkers = orders.map((order) => Marker(
      markerId: MarkerId(order.id),
      position: LatLng(order.pickupLocations.first.lat, order.pickupLocations.first.lng),
      infoWindow: InfoWindow(title: context.translate('new_order'), snippet: '${context.translate('your_profit')}: ${_currencyFormat.format(order.driverEarnings)} ${context.translate('sar')}', onTap: () => _navigateToDetails(order)),
    )).toSet();
    if (_markers.length != newMarkers.length || newMarkers.isEmpty && _markers.isNotEmpty) {
      if (mounted) setState(() => _markers = newMarkers);
    }
  }

  void _navigateToDetails(OrderModel order) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => OrderDetailsScreen(order: order)));
  }

  Widget _buildActiveOrderCard(OrderModel order) {
    return Card(
      key: ValueKey('active_${order.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Colors.amber, width: 1.5),
      ),
      elevation: 8,
      color: AppTheme.primaryColor,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.amber, borderRadius: BorderRadius.circular(10)),
                  child: Text(context.translate('active_trip'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.black)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: Colors.green[700], borderRadius: BorderRadius.circular(10)),
                  child: Text('${context.translate('your_profit')}: ${_currencyFormat.format(order.driverEarnings)} ${context.translate('sar')}', style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white)),
                ),
              ],
            ),
            const Spacer(),
            if (order.startedAt != null) _buildTripTimer(order.startedAt!),
            const SizedBox(height: 8),
            Text(
              '${context.translate('current_status')}: ${_getStatusArabic(order.status)}',
              style: GoogleFonts.almarai(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (order.startedAt != null)
              Text(
                '${context.translate('started_at')}: ${DateFormat('HH:mm').format(order.startedAt!)}',
                style: GoogleFonts.almarai(color: Colors.white70, fontSize: 12),
              ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: Material(
                color: Colors.green,
                borderRadius: BorderRadius.circular(15),
                child: InkWell(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (context) => ActiveTripScreen(order: order))),
                  borderRadius: BorderRadius.circular(15),
                  child: Center(
                    child: Text(context.translate('continue_trip'), style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripTimer(DateTime startedAt) {
    return StreamBuilder<int>(
      stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
      builder: (context, snapshot) {
        final duration = DateTime.now().difference(startedAt);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(15)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer, color: Colors.amber, size: 20),
              const SizedBox(width: 8),
              Text(
                _formatDuration(duration.inSeconds),
                style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22),
              ),
            ],
          ),
        );
      },
    );
  }

  String _getStatusArabic(OrderStatus status) {
    switch (status) {
      case OrderStatus.acceptedByDriver: return context.translate('waiting_payment');
      case OrderStatus.onWay: return context.translate('on_the_way');
      case OrderStatus.driverArrived: return context.translate('arrived');
      case OrderStatus.loading: return context.translate('loading');
      case OrderStatus.atDropoff: return context.translate('at_dropoff');
      case OrderStatus.unloading: return context.translate('unloading');
      case OrderStatus.driverCompleted: return context.translate('waiting_confirmation');
      default: return context.translate('active');
    }
  }

  Widget _buildOrderCard(OrderModel order) {
    double distance = 0;
    if (_currentPosition != null && order.pickupLocations.isNotEmpty) {
      distance = Geolocator.distanceBetween(_currentPosition!.latitude, _currentPosition!.longitude, order.pickupLocations.first.lat, order.pickupLocations.first.lng) / 1000;
    }

    return Card(
      key: ValueKey(order.id),
      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 6,
      color: AppTheme.primaryColor,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                              color: Colors.green[700],
                              borderRadius: BorderRadius.circular(12)
                          ),
                          child: Text(
                              '${_currencyFormat.format(order.driverEarnings)} ${context.translate('sar')}',
                              style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 20, color: Colors.white)
                          ),
                        ),
                        _OrderCountdown(createdAt: order.createdAt, onExpired: () {
                          if (mounted) setState(() {});
                        }),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${context.translate('order_category')}${order.vehicleName}',
                          style: GoogleFonts.almarai(fontSize: 14, color: Colors.greenAccent, fontWeight: FontWeight.bold),
                        ),
                        _buildTransportTypeBadge(order.transportType),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${context.translate('distance_away')}${distance.toStringAsFixed(1)} ${context.translate('km')}',
                      style: GoogleFonts.almarai(fontSize: 14, color: Colors.white.withOpacity(0.9)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 3.0),
                          child: Icon(Icons.location_on, color: Colors.greenAccent, size: 20),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(
                              order.pickupLocations.first.address,
                              style: GoogleFonts.almarai(fontSize: 14, color: Colors.white, height: 1.4),
                            )
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: Material(
                color: AppTheme.accentColor,
                borderRadius: BorderRadius.circular(15),
                child: InkWell(
                  onTap: () => _navigateToDetails(order),
                  borderRadius: BorderRadius.circular(15),
                  child: Center(
                    child: Text(
                      context.translate('view_details'),
                      style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransportTypeBadge(String type) {
    final bool isInternal = type == 'internal';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isInternal ? Colors.blue.withOpacity(0.2) : Colors.purple.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isInternal ? Colors.blueAccent : Colors.purpleAccent),
      ),
      child: Text(
        isInternal ? context.translate('internal_order') : context.translate('external_order'),
        style: GoogleFonts.almarai(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: isInternal ? Colors.blueAccent : Colors.purpleAccent
        ),
      ),
    );
  }
}

class _OrderCountdown extends StatefulWidget {
  final DateTime? createdAt;
  final VoidCallback onExpired;
  const _OrderCountdown({required this.createdAt, required this.onExpired});

  @override
  State<_OrderCountdown> createState() => _OrderCountdownState();
}

class _OrderCountdownState extends State<_OrderCountdown> {
  int _secondsRemaining = 600;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _calculateRemainingTime();
    _startTimer();
  }

  void _calculateRemainingTime() {
    if (widget.createdAt == null) {
      _secondsRemaining = 600;
      return;
    }
    final now = DateTime.now();
    final difference = now.difference(widget.createdAt!);
    _secondsRemaining = 600 - difference.inSeconds;
    if (_secondsRemaining < 0) _secondsRemaining = 0;
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        if (mounted) setState(() => _secondsRemaining--);
      } else {
        _timer?.cancel();
        widget.onExpired();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.red,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.timer_outlined, color: Colors.white, size: 20),
          const SizedBox(width: 6),
          Text(
            '${(_secondsRemaining ~/ 60)}:${(_secondsRemaining % 60).toString().padLeft(2, '0')}',
            style: GoogleFonts.almarai(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
    );
  }
}
