import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/theme/theme_notifier.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import 'package:naqledriver/core/services/notification_service.dart';
import '../../data/models/order_model.dart';

class ActiveTripScreen extends StatefulWidget {
  final OrderModel order;

  const ActiveTripScreen({super.key, required this.order});

  @override
  State<ActiveTripScreen> createState() => _ActiveTripScreenState();
}

class _ActiveTripScreenState extends State<ActiveTripScreen> {
  StreamSubscription<DocumentSnapshot>? _orderSubscription;
  bool _canStartTrip = false; 
  StreamSubscription<Position>? _positionStream;
  OrderModel? _currentOrder;
  Timer? _trackingTimer;
  Timer? _waitingTimer;
  int _waitingSeconds = 300; 
  String? _customerRealName; 
  bool _isUploading = false;
  
  double _distanceToTarget = 0;
  int _etaMinutes = 0;
  bool _isNearTarget = false;
  Position? _lastPosition;

  @override
  void initState() {
    super.initState();
    _currentOrder = widget.order;
    _listenToOrderUpdates();
    _fetchCustomerName(); 
    _startLocationTracking();
    _startPeriodicTrackingUpdate();

    if (_currentOrder?.status == OrderStatus.acceptedByDriver) {
      _startWaitingScreenLogic();
    }
  }

  void _startWaitingScreenLogic() {
    _startWaitingTimer();
  }

  void _startWaitingTimer() {
    _waitingTimer?.cancel();
    _waitingSeconds = 300;
    _waitingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_waitingSeconds > 0) {
        if (mounted) setState(() => _waitingSeconds--);
      } else {
        _waitingTimer?.cancel();
      }
    });
  }

  Future<void> _fetchCustomerName() async {
    if (_currentOrder?.userId != null) {
      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(_currentOrder!.userId)
            .get();
        
        if (userDoc.exists && mounted) {
          setState(() {
            _customerRealName = userDoc.data()?['fullName'];
          });
        }
      } catch (e) {
        debugPrint('Error fetching customer name: $e');
      }
    }
  }

  @override
  void dispose() {
    _orderSubscription?.cancel();
    _positionStream?.cancel();
    _trackingTimer?.cancel();
    _waitingTimer?.cancel();
    super.dispose();
  }

  void _listenToOrderUpdates() {
    _orderSubscription = FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.order.id)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.exists && mounted) {
        final orderData = snapshot.data() as Map<String, dynamic>;
        final String status = orderData['status'] ?? '';
        final String paymentStatus = orderData['paymentStatus'] ?? '';

        final oldStatus = _currentOrder?.status;
        final oldPaymentStatus = _currentOrder?.paymentStatus;
        final oldPoint = _currentOrder?.currentPointIndex;
        final oldPhotoRejected = _currentOrder?.photoRejected;
        
        setState(() {
          _currentOrder = OrderModel.fromFirestore(snapshot);
        });

        // التحقق من الحالة الجديدة بعد دفع العميل (on_way)
        if (status == 'on_way' && paymentStatus == 'paid') {
          _onPaymentConfirmed();
        }
        
        // التحقق من نجاح الدفع وإظهار Snackbar
        if (_currentOrder!.paymentStatus == 'paid' && oldPaymentStatus != 'paid') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.translate('payment_success_msg') ?? 'تم دفع المبلغ بنجاح! 💳', style: GoogleFonts.almarai()),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 5),
            ),
          );
        }

        if (oldStatus != null && (oldStatus != _currentOrder!.status || oldPoint != _currentOrder!.currentPointIndex)) {
          _notifyStatusChange();
          
          if (_currentOrder!.status == OrderStatus.acceptedByDriver) {
            _startWaitingTimer();
          } else {
            _waitingTimer?.cancel();
          }
        }

        if (_currentOrder!.photoRejected && oldPhotoRejected == false) {
           _showPhotoRejectedDialog();
        }

        if (_currentOrder!.status == OrderStatus.cancelled) {
          _handleCancellation();
        } else if (_currentOrder!.status == OrderStatus.completed && oldStatus != OrderStatus.completed) {
          _handleOrderCompletion();
        }
      }
    });
  }

  void _onPaymentConfirmed() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("💳 تم تأكيد الدفع بنجاح! السائق يمكنه التحرك الآن."),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 5),
        ),
      );
      setState(() {
        _canStartTrip = true; 
      });
    }
  }

  void _showPhotoRejectedDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.red),
            const SizedBox(width: 8),
            Text(context.translate('photo_rejected_title'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.red)),
          ],
        ),
        content: Text(context.translate('photo_rejected_msg'), style: GoogleFonts.almarai()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.translate('ok'))),
        ],
      ),
    );
  }

  void _notifyStatusChange() {
    String statusKey = _currentOrder!.status.value;
    String statusText = context.translate(statusKey);
    
    if (statusKey == 'on_way') {
       statusText = context.translate('on_the_way');
    } else if (statusKey == 'driver_arrived') {
       statusText = context.translate('arrived');
    }

    NotificationService.showGenericNotification(
      title: context.translate('notifications'),
      body: '${context.translate('current_status')}: $statusText',
      type: 'order_update'
    );
  }

  Future<void> _handleOrderCompletion() async {
    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(context.translate('order_completed_success'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.green)),
          content: Text(context.translate('completion_thank_you'), style: GoogleFonts.almarai()),
          actions: [
            TextButton(onPressed: () { Navigator.pop(context); Navigator.pop(context); }, child: Text(context.translate('back_to_home')))
          ],
        ),
      );
    }
  }

  Future<void> _handleCancellation() async {
    if (_currentOrder?.cancelledBy == 'driver') {
       if (mounted && Navigator.canPop(context)) Navigator.pop(context);
       return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      await FirebaseFirestore.instance.collection('drivers').doc(uid).update({'isOnline': true});
    }
    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(context.translate('alert'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
          content: Text(context.translate('customer_cancelled_msg'), style: GoogleFonts.almarai()),
          actions: [
            TextButton(onPressed: () { Navigator.pop(context); Navigator.pop(context); }, child: Text(context.translate('back_to_home')))
          ],
        ),
      );
    }
  }

  void _startLocationTracking() {
    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10),
    ).listen((Position position) {
      _lastPosition = position;
      _calculateMetrics(position);
    });
  }

  void _startPeriodicTrackingUpdate() {
    _trackingTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (_lastPosition != null && _currentOrder != null) {
        _updateTrackingInFirestore(_lastPosition!);
      }
    });
  }

  void _calculateMetrics(Position pos) {
    if (_currentOrder == null) return;
    final target = _getCurrentTarget();
    double distanceKm = Geolocator.distanceBetween(pos.latitude, pos.longitude, target.lat, target.lng) / 1000;
    int eta = (distanceKm / 35 * 60).round();
    if (eta < 1) eta = 1;

    if (mounted) {
      setState(() {
        _distanceToTarget = distanceKm;
        _etaMinutes = eta;
        _isNearTarget = distanceKm < 0.5;
      });
    }
  }

  Future<void> _updateTrackingInFirestore(Position pos) async {
    if (_currentOrder == null) return;
    
    if (_currentOrder!.status == OrderStatus.driverCompleted || 
        _currentOrder!.status == OrderStatus.completed || 
        _currentOrder!.status == OrderStatus.cancelled) return;

    await FirebaseFirestore.instance.collection('orders').doc(_currentOrder!.id).update({
      'driverLat': pos.latitude,
      'driverLng': pos.longitude,
      'remainingDistanceKm': double.parse(_distanceToTarget.toStringAsFixed(2)),
      'etaMinutes': _etaMinutes,
      'currentPointIndex': _currentOrder!.currentPointIndex,
    });
  }

  OrderLocation _getCurrentTarget() {
    final pickupsCount = _currentOrder!.pickupLocations.length;
    if (_currentOrder!.currentPointIndex < pickupsCount) {
      return _currentOrder!.pickupLocations[_currentOrder!.currentPointIndex];
    } else {
      int dropoffIndex = _currentOrder!.currentPointIndex - pickupsCount;
      if (dropoffIndex >= _currentOrder!.dropoffLocations.length) return _currentOrder!.dropoffLocations.last;
      return _currentOrder!.dropoffLocations[dropoffIndex];
    }
  }

  bool _isAtPickupPhase() => _currentPointIndex < _currentOrder!.pickupLocations.length;
  
  int get _currentPointIndex => _currentOrder?.currentPointIndex ?? 0;

  Future<bool> _confirmAction(String title, String message) async {
    return await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        content: Text(message, style: GoogleFonts.almarai()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true), 
            style: TextButton.styleFrom(foregroundColor: AppTheme.accentColor),
            child: Text(context.translate('confirm')),
          ),
        ],
      ),
    ) ?? false;
  }

  Future<void> _updateStatus(OrderStatus newStatus, {String? confirmMsg}) async {
    if (confirmMsg != null) {
      bool confirm = await _confirmAction(context.translate('confirm_status'), confirmMsg);
      if (!confirm) return;
    }

    await FirebaseFirestore.instance.collection('orders').doc(_currentOrder!.id).update({
      'status': newStatus.value,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _nextPoint({String? confirmMsg}) async {
    if (confirmMsg != null) {
      bool confirm = await _confirmAction(context.translate('confirm_transition'), confirmMsg);
      if (!confirm) return;
    }

    int nextIndex = _currentOrder!.currentPointIndex + 1;
    int totalPoints = _currentOrder!.pickupLocations.length + _currentOrder!.dropoffLocations.length;
    
    if (nextIndex < totalPoints) {
      await FirebaseFirestore.instance.collection('orders').doc(_currentOrder!.id).update({
        'currentPointIndex': nextIndex,
        'status': 'on_way', 
      });
    }
  }

  Future<bool> _showPhotoPreview(String imagePath) async {
    return await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.translate('photo_preview'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(imagePath), height: 300, fit: BoxFit.contain),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.translate('retake_photo'), style: const TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: Text(context.translate('confirm_photo'), style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    ) ?? false;
  }

  Future<void> _handleDropoffPhoto({bool isLast = false}) async {
    String title = isLast ? context.translate('complete_order') : context.translate('confirm_transition');
    String msg = isLast ? context.translate('complete_order_confirm') : context.translate('confirm_point_unloading_complete');
    
    bool confirm = await _confirmAction(title, msg);
    if (!confirm) return;

    final ImagePicker picker = ImagePicker();
    XFile? image;
    bool photoAccepted = false;

    while (!photoAccepted) {
      image = await picker.pickImage(source: ImageSource.camera, imageQuality: 50);
      if (image == null) return;
      
      photoAccepted = await _showPhotoPreview(image.path);
    }

    setState(() => _isUploading = true);

    try {
      final String fileName = 'dropoff_${_currentOrder!.id}_${_currentOrder!.currentPointIndex}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final storageRef = FirebaseStorage.instance.ref().child('orders_photos/$fileName');
      
      await storageRef.putFile(File(image!.path));
      final String downloadUrl = await storageRef.getDownloadURL();

      int pickupCount = _currentOrder!.pickupLocations.length;
      int currentDropoffLocalIndex = _currentOrder!.currentPointIndex - pickupCount;
      
      List<Map<String, dynamic>> updatedDropoffLocations = _currentOrder!.dropoffLocations.map((loc) => loc.toMap()).toList();
      
      if (currentDropoffLocalIndex >= 0 && currentDropoffLocalIndex < updatedDropoffLocations.length) {
        updatedDropoffLocations[currentDropoffLocalIndex]['deliveryProofImage'] = downloadUrl;
        updatedDropoffLocations[currentDropoffLocalIndex]['proofImage'] = downloadUrl;
      }

      List<String> updatedPhotos = List<String>.from(_currentOrder!.dropoffPhotos);
      if (_currentOrder!.photoRejected) {
         if (updatedPhotos.isNotEmpty) updatedPhotos.removeLast();
      }
      updatedPhotos.add(downloadUrl);

      Map<String, dynamic> updates = {
        'dropoffLocations': updatedDropoffLocations,
        'dropoffPhotos': updatedPhotos,
        'updatedAt': FieldValue.serverTimestamp(),
        'photoRejected': false, 
        'photoRejectionReason': null,
      };

      if (isLast) {
        updates['loadPhotoUrl'] = downloadUrl; 
        updates['status'] = OrderStatus.driverCompleted.value;
        updates['unloadedAt'] = FieldValue.serverTimestamp();
      } else {
        int nextIndex = _currentOrder!.currentPointIndex + 1;
        updates['currentPointIndex'] = nextIndex;
        updates['status'] = 'on_way'; 
      }

      await FirebaseFirestore.instance.collection('orders').doc(_currentOrder!.id).update(updates);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.translate('error_uploading_photo')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  void _showCancellationBottomSheet() {
    String? selectedReason;
    final TextEditingController otherReasonController = TextEditingController();
    final List<Map<String, String>> reasons = [
      {'key': 'cargo_larger_than_car'},
      {'key': 'location_not_ready'},
      {'key': 'difficulty_communicating'},
      {'key': 'customer_not_at_location'},
      {'key': 'other_reason'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
                left: 20, right: 20, top: 20
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 20),
                  Text(context.translate('cancellation_reason_title'), style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 15),
                  ...reasons.map((reason) => RadioListTile<String>(
                    title: Text(context.translate(reason['key']!)),
                    value: reason['key']!,
                    groupValue: selectedReason,
                    activeColor: Colors.red,
                    onChanged: (val) => setModalState(() => selectedReason = val),
                  )),
                  if (selectedReason == 'other_reason')
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: TextField(
                        controller: otherReasonController,
                        decoration: InputDecoration(
                          hintText: context.translate('write_reason_here'),
                          hintStyle: GoogleFonts.almarai(fontSize: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        maxLines: 2,
                      ),
                    ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: ElevatedButton(
                      onPressed: selectedReason == null ? null : () {
                        String finalReason = context.translate(selectedReason!);
                        if (selectedReason == 'other_reason') {
                          if (otherReasonController.text.trim().isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('please_write_reason'))));
                            return;
                          }
                          finalReason = otherReasonController.text.trim();
                        }
                        Navigator.pop(context);
                        _rejectOrder(finalReason);
                      },
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
                      child: Text(context.translate('take_photo_and_cancel'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            );
          }
        );
      }
    );
  }

  Future<void> _rejectOrder(String reason) async {
    final ImagePicker picker = ImagePicker();
    XFile? image;
    bool photoAccepted = false;

    while (!photoAccepted) {
      image = await picker.pickImage(source: ImageSource.camera, imageQuality: 50);
      if (image == null) return;
      
      photoAccepted = await _showPhotoPreview(image.path);
    }

    setState(() => _isUploading = true);

    try {
      final String fileName = 'reject_${_currentOrder!.id}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final storageRef = FirebaseStorage.instance.ref().child('cancellations/$fileName');
      
      await storageRef.putFile(File(image!.path));
      final String downloadUrl = await storageRef.getDownloadURL();

      final uid = FirebaseAuth.instance.currentUser?.uid;

      await FirebaseFirestore.instance.collection('orders').doc(_currentOrder!.id).update({
        'status': OrderStatus.cancelled.value,
        'cancelledBy': 'driver',
        'cancellationReason': reason,
        'cancellationPhotoUrl': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (uid != null) {
        await FirebaseFirestore.instance.collection('drivers').doc(uid).update({'isOnline': true});
      }

      if (mounted) {
        Navigator.pop(context); 
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.translate('order_cancelled_successfully'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.translate('error')}: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  void _makeCall() async => await launchUrl(Uri.parse('tel:${_currentOrder?.userPhone}'));
  void _openWhatsapp() async => await launchUrl(Uri.parse('https://wa.me/${_currentOrder?.userPhone}'));

  void _openInMaps() async {
    final target = _getCurrentTarget();
    final url = 'google.navigation:q=${target.lat},${target.lng}';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url));
    } else {
      await launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${target.lat},${target.lng}'));
    }
  }

  String _formatDuration(int totalSeconds) {
    int hours = totalSeconds ~/ 3600;
    int minutes = (totalSeconds % 3600) ~/ 60;
    int seconds = totalSeconds % 60;
    return "${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    if (_currentOrder == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    
    final themeNotifier = Provider.of<ThemeNotifier>(context);
    final bool isDark = themeNotifier.isDarkMode;

    // بمجرد أن تصبح الحالة on_way يتم عرض شاشة الرحلة حتى لو كان paymentStatus لم يتحدث بعد، 
    // لكن الـ Webhook يضمن تحديثهما معاً.
    if (_currentOrder!.status == OrderStatus.acceptedByDriver && !_canStartTrip) return _buildWaitingScreen(isDark);

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.white,
      appBar: AppBar(
        title: Text(context.translate('active_trip'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.map), onPressed: _openInMaps),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              _buildTrackingBanner(isDark),
              _buildTripTimeBanner(isDark),
              if (_currentOrder!.photoRejected) _buildRejectionAlert(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildCustomerContactCard(isDark),
                      const SizedBox(height: 24),
                      _buildDestinationMapCard(isDark),
                      const SizedBox(height: 24),
                      _buildOrderInfoCard(isDark),
                      if (_currentOrder!.selectedServices.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _buildSectionTitle(context.translate('extra_services_requested')),
                        _buildServicesList(isDark),
                      ],
                    ],
                  ),
                ),
              ),
              _buildControlButtons(isDark),
            ],
          ),
          if (_isUploading)
            Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 16),
                    Text(context.translate('processing'), style: const TextStyle(color: Colors.white, fontSize: 16)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRejectionAlert() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      color: Colors.red[50],
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.translate('photo_rejected_msg'),
              style: GoogleFonts.cairo(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaitingScreen(bool isDark) {
    String minutes = (_waitingSeconds ~/ 60).toString().padLeft(2, '0');
    String seconds = (_waitingSeconds % 60).toString().padLeft(2, '0');

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.white,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.payment, size: 80, color: AppTheme.primaryColor),
              const SizedBox(height: 24),
              Text(
                _currentOrder?.paymentStatus == 'failed' 
                    ? "فشلت عملية الدفع" 
                    : context.translate('waiting_customer_payment'), 
                style: GoogleFonts.cairo(
                  fontSize: 22, 
                  fontWeight: FontWeight.bold, 
                  color: _currentOrder?.paymentStatus == 'failed' ? Colors.red : (isDark ? Colors.white : Colors.black)
                )
              ),
              const SizedBox(height: 20),
              
              if (_currentOrder?.paymentStatus != 'failed')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.red.withOpacity(0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.timer, color: Colors.red, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        "$minutes:$seconds",
                        style: GoogleFonts.cairo(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              
              const SizedBox(height: 20),
              Text(
                _currentOrder?.paymentStatus == 'failed' 
                    ? "يرجى التواصل مع العميل أو انتظار محاولة أخرى"
                    : context.translate('waiting_payment_msg'), 
                textAlign: TextAlign.center, 
                style: GoogleFonts.almarai(fontSize: 14, color: Colors.grey)
              ),
              const SizedBox(height: 20),
              Text(
                "سيتم تحويلك تلقائياً للرحلة فور إتمام العميل للدفع",
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(fontSize: 12, color: AppTheme.primaryColor, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 40),
              if (_currentOrder?.paymentStatus != 'failed')
                const CircularProgressIndicator(),
              if (_currentOrder?.paymentStatus == 'failed')
                ElevatedButton(
                  onPressed: _makeCall,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                  child: Text("اتصال بالعميل", style: GoogleFonts.cairo(color: Colors.white)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTripTimeBanner(bool isDark) {
    if (_currentOrder?.startedAt == null) return const SizedBox();
    
    return StreamBuilder<int>(
      stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
      builder: (context, snapshot) {
        final duration = DateTime.now().difference(_currentOrder!.startedAt!);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            color: Colors.black,
            border: Border(bottom: BorderSide(color: Colors.white10))
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.play_circle_fill, color: Colors.amber, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    '${context.translate('elapsed_time')}: ${_formatDuration(duration.inSeconds)}',
                    style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                ],
              ),
              Text(
                '${context.translate('actual_start_time')}: ${DateFormat('HH:mm:ss').format(_currentOrder!.startedAt!)}',
                style: GoogleFonts.almarai(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        );
      }
    );
  }

  Widget _buildTrackingBanner(bool isDark) {
    String stageText = _getStageDescription();
    
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.green[700],
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            stageText,
            textAlign: TextAlign.center,
            style: GoogleFonts.cairo(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildBannerItemSmall(context.translate('remaining_distance'), '${_distanceToTarget.toStringAsFixed(1)} ${context.translate('km')}'),
              Container(width: 1, height: 20, color: Colors.white24),
              _buildBannerItemSmall(context.translate('estimated_time_remaining'), '$_etaMinutes ${context.translate('minute')}'),
            ],
          ),
        ],
      ),
    );
  }

  String _getStageDescription() {
    if (_currentOrder == null) return "";
    
    final int index = _currentOrder!.currentPointIndex;
    final int pickupCount = _currentOrder!.pickupLocations.length;
    
    switch (_currentOrder!.status) {
      case OrderStatus.onWay:
        if (index < pickupCount) {
          return "${context.translate('on_way_to_pickup')} (${index + 1})";
        } else {
          return "${context.translate('on_way_to_dropoff')} (${index - pickupCount + 1})";
        }
      case OrderStatus.driverArrived:
        return "${context.translate('arrived_at_pickup')} (${index + 1})";
      case OrderStatus.loading:
        return "${context.translate('loading')} (${index + 1})";
      case OrderStatus.atDropoff:
        return "${context.translate('at_dropoff')} (${index - pickupCount + 1})";
      case OrderStatus.unloading:
        return "${context.translate('unloading')} (${index - pickupCount + 1})";
      case OrderStatus.driverCompleted:
        return context.translate('waiting_customer_final_confirm');
      default:
        return context.translate(_currentOrder!.status.value);
    }
  }

  Widget _buildBannerItemSmall(String label, String value) {
    return Row(
      children: [
        Text('$label: ', style: GoogleFonts.almarai(color: Colors.white70, fontSize: 12)),
        Text(value, style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
      ],
    );
  }

  Widget _buildBannerItem(String label, String value) {
    return Column(
      children: [
        Text(label, style: GoogleFonts.almarai(color: Colors.white70, fontSize: 12)),
        Text(value, style: GoogleFonts.cairo(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
      ],
    );
  }

  Widget _buildCustomerContactCard(bool isDark) {
    final String customerDisplay = _customerRealName ?? _currentOrder!.userName ?? context.translate('customer');

    return Card(
      color: isDark ? Colors.grey[900] : Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: isDark ? Colors.white10 : Colors.grey[200]!)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(radius: 25, backgroundColor: AppTheme.primaryColor, child: Icon(Icons.person, color: Colors.white)),
              title: Text(customerDisplay, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18, color: isDark ? Colors.white : Colors.black)),
              subtitle: Text(_currentOrder!.userPhone ?? '', style: GoogleFonts.almarai(color: isDark ? Colors.grey : Colors.black54)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _contactButton(Icons.call, context.translate('call'), Colors.green, _makeCall)),
                const SizedBox(width: 12),
                Expanded(child: _contactButton(Icons.chat, context.translate('whatsapp'), Colors.teal, _openWhatsapp)),
              ],
            )
          ],
        ),
      ),
    );
  }

  Widget _contactButton(IconData icon, String label, Color color, VoidCallback onTap) {
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: Colors.white),
      label: Text(label, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
      style: ElevatedButton.styleFrom(backgroundColor: color, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
    );
  }

  Widget _buildDestinationMapCard(bool isDark) {
    final target = _getCurrentTarget();
    final bool isPickup = _isAtPickupPhase();
    
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isPickup ? Colors.green.withOpacity(0.5) : Colors.red.withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Icon(isPickup ? Icons.location_on : Icons.flag, color: isPickup ? Colors.green : Colors.red, size: 20),
                const SizedBox(width: 8),
                Text(isPickup ? '${context.translate('pickup_point')} (${_currentOrder!.currentPointIndex + 1})' : '${context.translate('dropoff_point')} (${_currentOrder!.currentPointIndex - _currentOrder!.pickupLocations.length + 1})', 
                  style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: isPickup ? Colors.green : Colors.red)),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(0),
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: Stack(
                children: [
                  GoogleMap(
                    initialCameraPosition: CameraPosition(target: LatLng(target.lat, target.lng), zoom: 15),
                    markers: {Marker(markerId: const MarkerId('target'), position: LatLng(target.lat, target.lng))},
                    liteModeEnabled: true,
                    zoomControlsEnabled: false,
                    onTap: (_) => _openInMaps(),
                  ),
                  Positioned.fill(child: Material(color: Colors.transparent, child: InkWell(onTap: _openInMaps))),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(target.address, style: GoogleFonts.almarai(fontSize: 14, color: isDark ? Colors.white : Colors.black87)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(Icons.layers, size: 16, color: target.floor > 1 ? Colors.orange : Colors.grey),
                    const SizedBox(width: 4),
                    Text(
                      target.floor <= 1 ? '${context.translate('floor')}: ${context.translate('ground_floor')}' : '${context.translate('floor')}: ${target.floor}',
                      style: GoogleFonts.almarai(fontSize: 12, fontWeight: FontWeight.bold, color: target.floor > 1 ? Colors.orange : Colors.grey),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServicesList(bool isDark) {
    return Column(
      children: _currentOrder!.selectedServices.map((service) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: isDark ? Colors.grey[900] : Colors.grey[50], borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            const Icon(Icons.build_circle, color: AppTheme.accentColor, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(service.name, style: GoogleFonts.almarai(fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black))),
            Text('${context.translate('count')}: ${service.count}', style: GoogleFonts.almarai(color: Colors.grey)),
          ],
        ),
      )).toList(),
    );
  }

  Widget _buildOrderInfoCard(bool isDark) {
    String orderId = _currentOrder!.id;
    String displayId = orderId.length > 8 ? '${orderId.substring(0, 8)}...' : orderId;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: isDark ? Colors.grey[900] : Colors.grey[50], borderRadius: BorderRadius.circular(15)),
      child: Column(
        children: [
          _rowInfo(context.translate('order_num'), '#$displayId', isDark, isBold: true),
          _rowInfo(context.translate('net_profit_from_order'), '${_currentOrder!.driverEarnings.toStringAsFixed(2)} ${context.translate('sar')}', isDark, isBold: true, valueColor: Colors.green),
          _rowInfo(context.translate('car_type'), _currentOrder!.vehicleName, isDark),
        ],
      ),
    );
  }

  Widget _rowInfo(String label, String value, bool isDark, {bool isBold = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: GoogleFonts.almarai(color: isDark ? Colors.grey : Colors.grey[600])),
          Text(value, style: GoogleFonts.cairo(fontWeight: isBold ? FontWeight.bold : FontWeight.normal, color: valueColor ?? (isDark ? Colors.white : Colors.black))),
        ],
      ),
    );
  }

  Widget _buildControlButtons(bool isDark) {
    String text = "";
    VoidCallback? action;
    
    switch (_currentOrder!.status) {
      case OrderStatus.onWay: 
        bool isPickup = _isAtPickupPhase();
        text = isPickup ? context.translate('arrived_at_pickup') : context.translate('arrived_at_dropoff'); 
        action = () => _updateStatus(
          isPickup ? OrderStatus.driverArrived : OrderStatus.atDropoff,
          confirmMsg: isPickup ? context.translate('confirm_arrival_pickup') : context.translate('confirm_arrival_dropoff')
        ); 
        break;
      
      case OrderStatus.driverArrived: 
        return Column(
          children: [
            _buildStatusWaitMessage(context.translate('waiting_customer_pickup_confirm'), Colors.orange),
            _buildRejectButton(isDark),
          ],
        );
      
      case OrderStatus.loading:
        bool hasMorePickups = _currentOrder!.currentPointIndex + 1 < _currentOrder!.pickupLocations.length;
        String btnText = hasMorePickups ? context.translate('go_to_next_pickup') : context.translate('loading_complete_go_to_dropoff'); 
        VoidCallback btnAction = () => _nextPoint(confirmMsg: hasMorePickups ? context.translate('confirm_point_loading_complete') : context.translate('confirm_all_loading_complete')); 
        
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: isDark ? Colors.black : Colors.white, border: Border(top: BorderSide(color: isDark ? Colors.white10 : Colors.grey[200]!))),
              child: SizedBox(
                width: double.infinity, height: 60,
                child: ElevatedButton(
                  onPressed: _isUploading ? null : btnAction,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentColor, 
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))
                  ),
                  child: Text(btnText, style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ),
            ),
            _buildRejectButton(isDark),
          ],
        );
      
      case OrderStatus.atDropoff: 
        text = context.translate('start_unloading_now');
        action = () => _updateStatus(OrderStatus.unloading, confirmMsg: context.translate('confirm_unloading_start')); 
        break;
      
      case OrderStatus.unloading:
        bool hasMoreDropoffs = _currentOrder!.currentPointIndex + 1 < (_currentOrder!.pickupLocations.length + _currentOrder!.dropoffLocations.length);
        if (hasMoreDropoffs) {
          text = _currentOrder!.photoRejected ? context.translate('retake_photo_and_next') : context.translate('take_photo_and_next_dropoff');
          action = () => _handleDropoffPhoto(isLast: false);
        } else {
          text = _currentOrder!.photoRejected ? context.translate('retake_photo_and_complete') : context.translate('take_photo_and_complete');
          action = () => _handleDropoffPhoto(isLast: true);
        }
        break;
      
      case OrderStatus.driverCompleted: 
        if (_currentOrder!.photoRejected) {
          return Container(
            padding: const EdgeInsets.all(20),
            child: SizedBox(
              width: double.infinity, height: 60,
              child: ElevatedButton(
                onPressed: () => _handleDropoffPhoto(isLast: true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))),
                child: Text(context.translate('retake_photo_and_complete'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
          );
        }
        return _buildStatusWaitMessage(context.translate('waiting_customer_final_confirm'), Colors.green);
      
      default: return const SizedBox();
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: isDark ? Colors.black : Colors.white, border: Border(top: BorderSide(color: isDark ? Colors.white10 : Colors.grey[200]!))),
      child: SizedBox(
        width: double.infinity, height: 60,
        child: ElevatedButton(
          onPressed: _isUploading ? null : action,
          style: ElevatedButton.styleFrom(
            backgroundColor: _currentOrder!.photoRejected ? Colors.red : AppTheme.accentColor,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))
          ),
          child: Text(text, style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
        ),
      ),
    );
  }

  Widget _buildRejectButton(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: SizedBox(
        width: double.infinity,
        height: 55,
        child: OutlinedButton.icon(
          onPressed: _isUploading ? null : _showCancellationBottomSheet,
          icon: const Icon(Icons.cancel_outlined, color: Colors.red),
          label: Text(context.translate('reject_order_technical'), style: GoogleFonts.cairo(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 14)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Colors.red),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))
          ),
        ),
      ),
    );
  }

  Widget _buildStatusWaitMessage(String message, Color color) {
    return Container(
      width: double.infinity, 
      padding: const EdgeInsets.all(24), 
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        border: Border(top: BorderSide(color: color.withOpacity(0.3)))
      ),
      child: Row(
        children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: color)),
          const SizedBox(width: 16),
          Expanded(child: Text(message, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: color, fontSize: 14))),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(title, style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)));
  }
}
