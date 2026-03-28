import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class RatingsScreen extends StatelessWidget {
  const RatingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.grey[50],
      appBar: AppBar(
        title: Text(context.translate('ratings'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        centerTitle: true,
      ),
      body: uid == null
          ? Center(child: Text(context.translate('login_required')))
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('drivers')
                  .doc(uid)
                  .collection('ratings')
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final ratingsDocs = snapshot.data?.docs ?? [];
                
                double avgRating = 0.0;
                if (ratingsDocs.isNotEmpty) {
                  double total = 0;
                  for (var doc in ratingsDocs) {
                    total += (doc.data() as Map<String, dynamic>)['rating'] ?? 0;
                  }
                  avgRating = total / ratingsDocs.length;
                }

                return Column(
                  children: [
                    _buildHeaderStats(uid, avgRating, ratingsDocs.length, isDark, context),
                    Expanded(
                      child: ratingsDocs.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.star_border, size: 80, color: Colors.grey[300]),
                                  const SizedBox(height: 16),
                                  Text(context.translate('no_ratings'), style: GoogleFonts.almarai(color: Colors.grey)),
                                ],
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              itemCount: ratingsDocs.length,
                              itemBuilder: (context, index) {
                                final data = ratingsDocs[index].data() as Map<String, dynamic>;
                                return _buildRatingCard(context, data, isDark);
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildHeaderStats(String uid, double avgRating, int ratingsCount, bool isDark, BuildContext context) {
    return FutureBuilder<DocumentSnapshot>(
      future: FirebaseFirestore.instance.collection('drivers').doc(uid).get(),
      builder: (context, snapshot) {
        final driverData = snapshot.data?.data() as Map<String, dynamic>? ?? {};
        final Map<String, dynamic> tier = driverData['tier'] ?? {'name': context.translate('tier_new'), 'color': '#BDBDBD'};
        
        Color tierColor;
        try { tierColor = Color(int.parse(tier['color'].replaceAll('#', '0xFF'))); } catch (e) { tierColor = Colors.grey; }

        return FutureBuilder<AggregateQuerySnapshot>(
          future: FirebaseFirestore.instance.collection('orders').where('driverId', isEqualTo: uid).where('status', isEqualTo: 'completed').count().get(),
          builder: (context, orderSnapshot) {
            final int completedOrders = orderSnapshot.data?.count ?? 0;

            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
              decoration: BoxDecoration(
                color: tierColor,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [BoxShadow(color: tierColor.withOpacity(0.3), blurRadius: 15, offset: const Offset(0, 8))],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(child: Icon(Icons.star, size: 180, color: Colors.white.withOpacity(0.15))),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildHeaderStatItem(context.translate('ratings'), ratingsCount.toString(), Icons.star_outline),
                      Column(
                        children: [
                          Text(
                            avgRating.toStringAsFixed(1),
                            style: GoogleFonts.cairo(fontSize: 52, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppTheme.primaryColor, height: 1.1),
                          ),
                          _buildDynamicStars(avgRating, isDark ? Colors.white : AppTheme.primaryColor),
                        ],
                      ),
                      _buildHeaderStatItem(context.translate('trips'), completedOrders.toString(), Icons.local_shipping_outlined),
                    ],
                  ),
                ],
              ),
            );
          }
        );
      },
    );
  }

  Widget _buildDynamicStars(double rating, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (index) {
        if (index < rating.floor()) return Icon(Icons.star, color: color, size: 22);
        if (index < rating && (rating - index) >= 0.5) return Icon(Icons.star_half, color: color, size: 22);
        return Icon(Icons.star_border, color: color.withOpacity(0.5), size: 22);
      }),
    );
  }

  Widget _buildHeaderStatItem(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: Colors.white, size: 34),
        const SizedBox(height: 8),
        Text(value, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 30, color: Colors.white)),
        Text(label, style: GoogleFonts.almarai(color: Colors.white.withOpacity(0.8), fontSize: 12)),
      ],
    );
  }

  Widget _buildRatingCard(BuildContext context, Map<String, dynamic> data, bool isDark) {
    final double rating = (data['rating'] ?? 0).toDouble();
    final DateTime? date = (data['createdAt'] as Timestamp?)?.toDate();
    final String summary = data['feedback'] ?? (data['traits'] as List?)?.join(' ، ') ?? context.translate('no_comment');

    return Card(
      color: isDark ? Colors.grey[900] : Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      elevation: 2,
      child: InkWell(
        onTap: () => _showRatingDetails(context, data, isDark),
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(context.translate('naqle_customer'), style: GoogleFonts.almarai(fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppTheme.primaryColor)),
                  if (date != null)
                    Text(DateFormat('yyyy/MM/dd').format(date), style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: List.generate(5, (i) => Icon(i < rating ? Icons.star : Icons.star_border, color: Colors.amber, size: 16)),
              ),
              const SizedBox(height: 10),
              Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.white70 : Colors.black87),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showRatingDetails(BuildContext context, Map<String, dynamic> data, bool isDark) {
    final double rating = (data['rating'] ?? 0).toDouble();
    final String feedback = data['feedback'] ?? "";
    final List<dynamic> traits = data['traits'] ?? [];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: isDark ? Colors.grey[900] : Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(25))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.translate('customer_feedback'), style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            _buildDynamicStars(rating, Colors.amber),
            const Divider(height: 32),
            if (traits.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: traits.map((t) => Chip(
                  label: Text(t.toString(), style: const TextStyle(fontSize: 11, color: Colors.white)),
                  backgroundColor: AppTheme.primaryColor,
                )).toList(),
              ),
              const SizedBox(height: 16),
            ],
            Text(feedback.isNotEmpty ? feedback : context.translate('no_comment'), textAlign: TextAlign.center, style: GoogleFonts.almarai(fontSize: 15, height: 1.5)),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
