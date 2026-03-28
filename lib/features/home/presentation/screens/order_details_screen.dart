import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/routes/app_routes.dart';
import 'package:naqledriver/core/services/notification_service.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import '../../data/models/order_model.dart';
import 'active_trip_screen.dart';

class OrderDetailsScreen extends StatefulWidget {
  final OrderModel order;

  const OrderDetailsScreen({super.key, required this.order});

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  bool _isProcessing = false;
  Timer? _timeoutTimer;
  int _remainingSeconds = 180;

  @override
  void initState() {
    super.initState();
    // تشغيل صوت الطلب الجديد فور دخول الصفحة لضمان استمراره
    NotificationService.startOrderSound();
    _startTimeoutTimer();
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    // ملاحظة: تم إزالة stopOrderSound من هنا لضمان بقاء الصوت حتى يتم القبول أو الرفض فعلياً
    super.dispose();
  }

  void _startTimeoutTimer() {
    _timeoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        if (mounted) setState(() => _remainingSeconds--);
      } else {
        _handleTimeout();
      }
    });
  }

  Future<void> _handleTimeout() async {
    await NotificationService.stopOrderSound();
    _timeoutTimer?.cancel();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      try {
        final driverRef = FirebaseFirestore.instance.collection('drivers').doc(uid);
        final doc = await driverRef.get();
        int missedCount = (doc.data()?['missedOrdersCount'] ?? 0) + 1;

        if (missedCount >= 2) {
          await driverRef.update({
            'isOnline': false,
            'missedOrdersCount': 0,
          });
          if (mounted) {
            context.go(AppRoutes.dashboard);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.translate('offline_status_msg'), style: GoogleFonts.almarai())),
            );
          }
        } else {
          await driverRef.update({'missedOrdersCount': missedCount});
          if (mounted) Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) Navigator.pop(context);
      }
    }
  }

  Future<void> _rejectOrder() async {
    // إيقاف الصوت عند الرفض الصريح
    await NotificationService.stopOrderSound();
    setState(() => _isProcessing = true);
    _timeoutTimer?.cancel();
    final uid = FirebaseAuth.instance.currentUser?.uid;

    try {
      final driverRef = FirebaseFirestore.instance.collection('drivers').doc(uid);
      final driverDoc = await driverRef.get();
      int rejectionCount = (driverDoc.data()?['rejectionCount'] ?? 0) + 1;

      if (rejectionCount >= 2) {
        await driverRef.update({
          'isBlocked': true,
          'blockReason': context.translate('rejection_block_reason'),
          'rejectionCount': 0,
          'isOnline': false,
        });
        if (mounted) context.go(AppRoutes.blocked);
      } else {
        await driverRef.update({'rejectionCount': rejectionCount});
        if (mounted) context.pop();
      }
    } catch (e) {
      setState(() => _isProcessing = false);
    }
  }

  void _showAcceptanceConfirmation() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark ? Colors.grey[900] : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 24),
            Text(context.translate('confirm_order_acceptance'), style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(
              context.translate('ensure_extra_services'),
              textAlign: TextAlign.center,
              style: GoogleFonts.almarai(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 20),
            if (widget.order.selectedServices.isEmpty)
              Text(context.translate('no_extra_services'), style: GoogleFonts.almarai(color: Colors.green, fontWeight: FontWeight.bold))
            else
              ...widget.order.selectedServices.map((s) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withOpacity(0.05), 
                  borderRadius: BorderRadius.circular(12)
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, color: Colors.green, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(s.name, style: GoogleFonts.almarai(fontWeight: FontWeight.bold))),
                    Text('${context.translate('count')}: ${s.count}', style: GoogleFonts.almarai(fontSize: 12)),
                  ],
                ),
              )).toList(),
            const SizedBox(height: 32),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 56), 
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      side: const BorderSide(color: Colors.red),
                    ),
                    child: Text(context.translate('cancel'), style: GoogleFonts.cairo(color: Colors.red, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      _acceptOrder();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green, 
                      minimumSize: const Size(0, 56), 
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))
                    ),
                    child: Text(context.translate('confirm_and_start'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _acceptOrder() async {
    // إيقاف الصوت فور القبول
    await NotificationService.stopOrderSound();
    setState(() => _isProcessing = true);
    _timeoutTimer?.cancel();
    final uid = FirebaseAuth.instance.currentUser?.uid;

    try {
      final driverDoc = await FirebaseFirestore.instance.collection('drivers').doc(uid).get();
      final driverData = driverDoc.data()!;

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        DocumentReference orderRef = FirebaseFirestore.instance.collection('orders').doc(widget.order.id);
        DocumentSnapshot orderSnap = await transaction.get(orderRef);

        if (orderSnap.get('status') != 'new') {
          throw Exception(context.translate('another_driver_accepted'));
        }

        final plateDetails = driverData['carPlateDetails'] as Map?;
        String? vehiclePlate;
        if (plateDetails != null) {
          vehiclePlate = "${plateDetails['arabic'] ?? ''} ${plateDetails['numbers'] ?? ''}";
        } else {
          vehiclePlate = driverData['carPlate']?.toString();
        }

        transaction.update(orderRef, {
          'status': 'accepted_by_driver', 
          'totalPrice': widget.order.finalTotal,
          'driverId': uid,
          'driverName': driverData['fullName'],
          'driverPhone': driverData['phoneNumber'],
          'driverWhatsapp': driverData['phoneNumber'], 
          'driverPhoto': (driverData['images'] as Map?)?['profile'],
          'vehiclePlate': vehiclePlate,
          'acceptedAt': FieldValue.serverTimestamp(),
          'startedAt': FieldValue.serverTimestamp(),
          'currentPointIndex': 0, 
        });

        transaction.update(FirebaseFirestore.instance.collection('drivers').doc(uid), {
          'rejectionCount': 0,
          'missedOrdersCount': 0,
        });
      });

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => ActiveTripScreen(order: widget.order)),
      );
    } catch (e) {
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceAll('Exception:', ''), style: GoogleFonts.almarai())),
      );
      if (e.toString().contains('سائق آخر') || e.toString().contains('another driver')) {
        context.pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.white,
      appBar: AppBar(
        title: Text(context.translate('order_details'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  '${(_remainingSeconds ~/ 60)}:${(_remainingSeconds % 60).toString().padLeft(2, '0')}',
                  style: GoogleFonts.almarai(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white),
                ),
              ),
            ),
          )
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStatusBadge(isDark),
                _buildTransportTypeBadge(widget.order.transportType, isDark),
              ],
            ),
            const SizedBox(height: 16),
            _buildVehicleInfoSection(isDark),
            const SizedBox(height: 24),
            _buildMetricsSection(isDark),
            const SizedBox(height: 32),
            _buildCargoSection(isDark),
            const SizedBox(height: 32),
            _buildSectionTitle(context.translate('pickup_points'), isDark),
            ...widget.order.pickupLocations.map((loc) => _buildLocationItem(loc, Icons.location_on, Colors.green, isDark)),
            const Divider(height: 40, color: Colors.grey),
            _buildSectionTitle(context.translate('dropoff_points'), isDark),
            ...widget.order.dropoffLocations.map((loc) => _buildLocationItem(loc, Icons.flag, Colors.red, isDark)),
            const Divider(height: 40, color: Colors.grey),
            if (widget.order.selectedServices.isNotEmpty) ...[
              _buildSectionTitle(context.translate('extra_services_requested'), isDark),
              _buildServicesList(isDark),
              const Divider(height: 40, color: Colors.grey),
            ],
            _buildPriceSection(isDark),
            const SizedBox(height: 40),
            if (_isProcessing)
              const Center(child: CircularProgressIndicator())
            else
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _rejectOrder,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red, 
                        minimumSize: const Size(0, 56),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      child: Text(context.translate('reject'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _showAcceptanceConfirmation,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green, 
                        minimumSize: const Size(0, 56),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      child: Text(context.translate('accept_and_start'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildVehicleInfoSection(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.blueGrey.withOpacity(0.05),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isDark ? Colors.white10 : Colors.blueGrey.withOpacity(0.1)),
      ),
      child: Row(
        children: [
          const Icon(Icons.local_shipping, color: AppTheme.primaryColor, size: 28),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.translate('required_vehicle_type'), style: GoogleFonts.almarai(fontSize: 12, color: Colors.grey)),
              Text(widget.order.vehicleName, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCargoSection(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(context.translate('cargo_details'), isDark),
        if (widget.order.cargoDescription != null && widget.order.cargoDescription!.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[900] : Colors.grey[50],
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? Colors.white10 : Colors.grey[200]!),
            ),
            child: Text(
              widget.order.cargoDescription!,
              style: GoogleFonts.almarai(fontSize: 14, height: 1.5),
            ),
          ),
        if (widget.order.cargoImages.isNotEmpty)
          SizedBox(
            height: 120,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: widget.order.cargoImages.length,
              itemBuilder: (context, index) {
                return GestureDetector(
                  onTap: () => _showImageDialog(widget.order.cargoImages[index]),
                  child: Container(
                    width: 120,
                    margin: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      image: DecorationImage(
                        image: NetworkImage(widget.order.cargoImages[index]),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void _showImageDialog(String imageUrl) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(10),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              child: Image.network(imageUrl, fit: BoxFit.contain),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 30),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricsSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : AppTheme.primaryColor.withOpacity(0.05),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isDark ? Colors.white10 : AppTheme.primaryColor.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMetricItem(Icons.route, '${widget.order.distanceKm.toStringAsFixed(2)} ${context.translate('km')}', context.translate('distance'), isDark),
          _buildMetricItem(Icons.access_time, widget.order.durationText, context.translate('estimated_time'), isDark),
        ],
      ),
    );
  }

  Widget _buildMetricItem(IconData icon, String value, String label, bool isDark) {
    return Column(
      children: [
        Icon(icon, color: isDark ? Colors.white70 : AppTheme.primaryColor),
        const SizedBox(height: 8),
        Text(value, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18, color: isDark ? Colors.white : Colors.black)),
        Text(label, style: GoogleFonts.almarai(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600])),
      ],
    );
  }

  Widget _buildServicesList(bool isDark) {
    return Column(
      children: widget.order.selectedServices.map((service) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey[900] : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isDark ? Colors.white10 : Colors.grey[200]!),
        ),
        child: Row(
          children: [
            Icon(Icons.build_circle, color: isDark ? Colors.orangeAccent : AppTheme.accentColor, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Text(service.name, style: GoogleFonts.almarai(fontWeight: FontWeight.w600, color: isDark ? Colors.white : Colors.black))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: isDark ? Colors.black26 : Colors.grey[100], borderRadius: BorderRadius.circular(10)),
              child: Text('${context.translate('count')}: ${service.count}', style: GoogleFonts.almarai(fontSize: 12, color: isDark ? Colors.grey[300] : Colors.grey[700])),
            ),
          ],
        ),
      )).toList(),
    );
  }

  Widget _buildStatusBadge(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : AppTheme.primaryColor.withOpacity(0.1), 
        borderRadius: BorderRadius.circular(20)
      ),
      child: Text(
        context.translate('new_order'), 
        style: GoogleFonts.almarai(color: isDark ? Colors.white : AppTheme.primaryColor, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildTransportTypeBadge(String type, bool isDark) {
    final bool isInternal = type == 'internal';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isInternal ? Colors.blue.withOpacity(0.1) : Colors.purple.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isInternal ? Colors.blue.withOpacity(0.3) : Colors.purple.withOpacity(0.3)),
      ),
      child: Text(
        isInternal ? context.translate('internal_order') : context.translate('external_order'),
        style: GoogleFonts.almarai(
          color: isInternal ? Colors.blue : Colors.purple,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Text(
        title, 
        style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppTheme.primaryColor)
      ),
    );
  }

  Widget _buildLocationItem(OrderLocation location, IconData icon, Color color, bool isDark) {
    String floorText = location.floor <= 1 ? '${context.translate('floor')}: ${context.translate('ground_floor')}' : '${context.translate('floor')}: ${location.floor}';
    bool isHighFloor = location.floor > 1;

    return Padding(
      padding: const EdgeInsets.only(bottom: 24.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(location.address, style: GoogleFonts.almarai(fontSize: 15, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87, height: 1.4)),
                if (location.description != null && location.description!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${context.translate('additional_desc')}: ${location.description}',
                      style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.grey[400] : Colors.grey[700]),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.layers, size: 16, color: isHighFloor ? Colors.orange : Colors.grey),
                    const SizedBox(width: 4),
                    Text(
                      floorText,
                      style: GoogleFonts.almarai(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isHighFloor ? Colors.orange : (isDark ? Colors.grey[400] : Colors.grey[700]),
                      ),
                    ),
                  ],
                ),
                if (location.imageUrl != null && location.imageUrl!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: GestureDetector(
                      onTap: () => _showImageDialog(location.imageUrl!),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          location.imageUrl!,
                          height: 100,
                          width: 150,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceSection(bool isDark) {
    final String locale = Localizations.localeOf(context).languageCode;
    final NumberFormat currencyFormat = NumberFormat('#,##0.00', locale == 'ar' ? 'ar_SA' : 'en_US');
    
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.grey[50],
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isDark ? Colors.white10 : Colors.grey[200]!),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.translate('net_profit_from_order'), style: GoogleFonts.almarai(color: isDark ? Colors.grey[400] : Colors.grey[600])),
                  Text(
                    '${currencyFormat.format(widget.order.driverEarnings)} ${context.translate('sar')}', 
                    style: GoogleFonts.cairo(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.green) 
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(context.translate('payment_method'), style: GoogleFonts.almarai(color: isDark ? Colors.grey[400] : Colors.grey[600])),
                  Text(
                    widget.order.paymentMethod == 'cash' ? context.translate('cash') : context.translate('wallet_payment'),
                    style: GoogleFonts.almarai(fontWeight: FontWeight.bold, fontSize: 16, color: isDark ? Colors.white : Colors.black)
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
