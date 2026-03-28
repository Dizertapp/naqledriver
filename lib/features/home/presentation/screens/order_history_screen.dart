import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import '../../data/models/order_model.dart';

class OrderHistoryScreen extends StatelessWidget {
  const OrderHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final String locale = Localizations.localeOf(context).languageCode;
    final NumberFormat currencyFormat = NumberFormat('#,##0.00', locale == 'ar' ? 'ar_SA' : 'en_US');

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.grey[50],
      appBar: AppBar(
        title: Text(context.translate('history'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
      ),
      body: uid == null
          ? Center(child: Text(context.translate('login_required')))
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('orders')
                  .where('driverId', isEqualTo: uid)
                  .where('status', whereIn: ['completed', 'cancelled', 'driver_completed'])
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.history, size: 80, color: Colors.grey[300]),
                        const SizedBox(height: 16),
                        Text(context.translate('no_past_orders'), style: GoogleFonts.almarai(color: Colors.grey)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: snapshot.data!.docs.length,
                  itemBuilder: (context, index) {
                    final order = OrderModel.fromFirestore(snapshot.data!.docs[index]);
                    return _buildOrderHistoryItem(context, order, isDark, currencyFormat);
                  },
                );
              },
            ),
    );
  }

  Widget _buildOrderHistoryItem(BuildContext context, OrderModel order, bool isDark, NumberFormat format) {
    Color statusColor = Colors.green;
    String statusKey = 'completed';

    if (order.status == OrderStatus.cancelled) {
      statusColor = Colors.red;
      statusKey = 'cancelled';
    } else if (order.status == OrderStatus.driverCompleted) {
      statusColor = Colors.orange;
      statusKey = 'waiting_customer_confirm';
    }

    // Safe substring for order ID
    String displayId = order.id.length > 6 ? '${order.id.substring(0, 6)}...' : order.id;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: isDark ? Colors.white10 : Colors.grey[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${context.translate('order_num')}$displayId',
                style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  context.translate(statusKey),
                  style: GoogleFonts.almarai(fontSize: 12, color: statusColor, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              const Icon(Icons.location_on, size: 18, color: Colors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  order.pickupLocations.isNotEmpty ? order.pickupLocations.first.address : '',
                  style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.white70 : Colors.grey[700]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.flag, size: 18, color: Colors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  order.dropoffLocations.isNotEmpty ? order.dropoffLocations.first.address : '',
                  style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.white70 : Colors.grey[700]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (order.createdAt != null)
                Text(
                  DateFormat('yyyy/MM/dd HH:mm').format(order.createdAt!),
                  style: GoogleFonts.almarai(fontSize: 12, color: Colors.grey),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(context.translate('net_profit'), style: GoogleFonts.almarai(fontSize: 10, color: Colors.grey)),
                  Text(
                    '${format.format(order.driverEarnings)} ${context.translate('sar')}',
                    style: GoogleFonts.cairo(
                      fontWeight: FontWeight.bold, 
                      fontSize: 16, 
                      color: Colors.green
                    ),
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
