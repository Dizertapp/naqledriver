import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class WalletScreen extends StatelessWidget {
  const WalletScreen({super.key});

  void _showWithdrawDialog(BuildContext context, double balance) {
    if (balance < 100) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(context.translate('withdraw_dialog_title'), textAlign: TextAlign.right, style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
          content: Text('${context.translate('min_withdraw_msg')} ${balance.toStringAsFixed(2)} ${context.translate('sar')}.', 
            textAlign: TextAlign.right, style: GoogleFonts.almarai()),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(context.translate('ok'), style: GoogleFonts.cairo())),
          ],
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.translate('withdraw_redirect_msg')))
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final String locale = Localizations.localeOf(context).languageCode;
    final NumberFormat currencyFormat = NumberFormat('#,##0.00', locale == 'ar' ? 'ar_SA' : 'en_US');

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.grey[50],
      appBar: AppBar(
        title: Text(context.translate('wallet'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      body: uid == null
          ? Center(child: Text(context.translate('login_required')))
          : StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance.collection('drivers').doc(uid).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (!snapshot.hasData || !snapshot.data!.exists) {
                  return Center(child: Text(context.translate('no_driver_data')));
                }

                final driverData = snapshot.data!.data() as Map<String, dynamic>;
                final double walletBalance = (driverData['walletBalance'] ?? 0.0).toDouble();
                final double totalEarnings = (driverData['totalEarnings'] ?? 0.0).toDouble();

                return CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: RepaintBoundary(
                        child: _buildHeaderSection(context, walletBalance, totalEarnings, currencyFormat, isDark),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              context.translate('transaction_history'),
                              style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black),
                            ),
                            const Icon(Icons.history, color: AppTheme.accentColor),
                          ],
                        ),
                      ),
                    ),
                    _buildTransactionsList(uid, isDark, currencyFormat),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildHeaderSection(BuildContext context, double balance, double earnings, NumberFormat format, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.primaryColor, AppTheme.primaryColor.withBlue(80)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(25),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryColor.withOpacity(0.2), 
              blurRadius: 10, 
              offset: const Offset(0, 5)
            )
          ],
        ),
        child: Column(
          children: [
            Text(context.translate('available_balance'), style: GoogleFonts.almarai(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 8),
            Text(
              '${format.format(balance)} ${context.translate('sar')}',
              style: GoogleFonts.cairo(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
            ),
            const Divider(height: 40, color: Colors.white24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildSummaryItem(context.translate('total_earnings'), earnings, format, context),
                Container(width: 1, height: 40, color: Colors.white24),
                _buildSummaryAction(Icons.account_balance_wallet, context.translate('withdraw_balance'), () => _showWithdrawDialog(context, balance)),
              ],
            )
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryItem(String label, double value, NumberFormat format, BuildContext context) {
    return Column(
      children: [
        Text(label, style: GoogleFonts.almarai(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 4),
        Text('${format.format(value)} ${context.translate('sar')}', style: GoogleFonts.cairo(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildSummaryAction(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Icon(icon, color: Colors.white, size: 24),
            const SizedBox(height: 4),
            Text(label, style: GoogleFonts.almarai(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _buildTransactionsList(String uid, bool isDark, NumberFormat format) {
    return StreamBuilder<QuerySnapshot>(
      // استخدام Sub-collection الموحد Wallet_states حسب تعليماتك
      stream: FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .collection('Wallet_states')
          .orderBy('Timestamp', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SliverToBoxAdapter(child: Center(child: Padding(padding: EdgeInsets.all(50.0), child: CircularProgressIndicator())));
        }
        
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 64, color: Colors.grey[400]),
                  const SizedBox(height: 16),
                  Text(context.translate('no_transactions'), style: GoogleFonts.almarai(color: Colors.grey)),
                ],
              ),
            ),
          );
        }

        final List<DocumentSnapshot> docs = snapshot.data!.docs;

        return SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final tx = docs[index].data() as Map<String, dynamic>;
              
              // استخدام الهيكلة الجديدة بالأسماء الدقيقة (PascalCase)
              final DateTime? date = (tx['Timestamp'] as Timestamp?)?.toDate();
              final double amount = (tx['Amount'] ?? 0.0).toDouble();
              final String type = tx['Type'] ?? 'credit';
              final bool isCredit = type == 'credit';
              final String title = tx['Title'] ?? context.translate('transaction');
              
              return RepaintBoundary(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey[900] : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: isDark ? Colors.white10 : Colors.grey[200]!),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isCredit ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isCredit ? Icons.arrow_downward : Icons.arrow_upward, 
                          color: isCredit ? Colors.green : Colors.red, 
                          size: 20
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 14, color: isDark ? Colors.white : Colors.black87),
                            ),
                            if (date != null)
                              Text(
                                DateFormat('yyyy/MM/dd | HH:mm').format(date),
                                style: GoogleFonts.almarai(fontSize: 11, color: Colors.grey),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        '${isCredit ? '+' : '-'}${format.format(amount)}',
                        style: GoogleFonts.cairo(
                          fontWeight: FontWeight.bold, 
                          fontSize: 16, 
                          color: isCredit ? Colors.green : Colors.red
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
            childCount: docs.length,
          ),
        );
      },
    );
  }
}
