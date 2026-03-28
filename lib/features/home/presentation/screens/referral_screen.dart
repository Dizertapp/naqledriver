import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class ReferralScreen extends StatefulWidget {
  const ReferralScreen({super.key});

  @override
  State<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends State<ReferralScreen> {
  final user = FirebaseAuth.instance.currentUser;
  String _referralCode = '';
  bool _isLoading = true;
  int _totalReferrals = 0;
  int _successfulReferrals = 0;

  @override
  void initState() {
    super.initState();
    _loadReferralData();
  }

  Future<void> _loadReferralData() async {
    if (user == null) return;
    try {
      final doc = await FirebaseFirestore.instance.collection('drivers').doc(user!.uid).get();
      if (doc.exists) {
        String code = doc.data()?['referralCode'] ?? user!.uid.substring(0, 8).toUpperCase();
        
        final referralsQuery = await FirebaseFirestore.instance
            .collection('drivers')
            .where('referredBy', isEqualTo: code)
            .get();
        
        int successful = 0;
        for (var doc in referralsQuery.docs) {
          if (doc.data()['hasCompletedFirstOrder'] == true) {
            successful++;
          }
        }

        if (mounted) {
          setState(() {
            _referralCode = code;
            _totalReferrals = referralsQuery.docs.length;
            _successfulReferrals = successful;
            _isLoading = false;
          });
        }

        if (doc.data()?['referralCode'] == null) {
          await FirebaseFirestore.instance.collection('drivers').doc(user!.uid).update({
            'referralCode': _referralCode,
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading referral data: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showCopySuccessModal() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 60),
            const SizedBox(height: 20),
            Text(
              context.translate('copied'),
              style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 12),
            Text(
              context.translate('copy_success_msg'),
              textAlign: TextAlign.center,
              style: GoogleFonts.almarai(fontSize: 14, color: Colors.grey[700]),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(context.translate('ok'), style: GoogleFonts.cairo(color: Colors.white)),
              ),
            )
          ],
        ),
      ),
    );
  }

  void _copyToClipboard() {
    Clipboard.setData(ClipboardData(text: _referralCode));
    _showCopySuccessModal();
  }

  void _shareReferral() {
    final String message = context.translate('share_message').replaceAll('CODE_PLACEHOLDER', _referralCode);
    Share.share(message);
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF5F7F9),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryColor,
        title: Text(context.translate('referral_program'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                _buildHeaderCard(),
                const SizedBox(height: 20),
                _buildStatsRow(isDark),
                const SizedBox(height: 30),
                _buildHowItWorks(isDark),
                const SizedBox(height: 30),
                _buildReferralCodeSection(isDark),
                const SizedBox(height: 40),
                _buildActionButtons(),
              ],
            ),
          ),
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppTheme.primaryColor, AppTheme.primaryColor.withOpacity(0.8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(25),
        boxShadow: [BoxShadow(color: AppTheme.primaryColor.withOpacity(0.3), blurRadius: 15, offset: const Offset(0, 8))],
      ),
      child: Column(
        children: [
          const Icon(Icons.card_giftcard, size: 60, color: Colors.orangeAccent),
          const SizedBox(height: 16),
          Text(
            context.translate('earn_free_credit'),
            style: GoogleFonts.cairo(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            context.translate('referral_desc'),
            textAlign: TextAlign.center,
            style: GoogleFonts.almarai(color: Colors.white.withOpacity(0.9), fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow(bool isDark) {
    return Row(
      children: [
        _buildStatCard(context.translate('total_referrals'), '$_totalReferrals', Icons.people_outline, Colors.blue, isDark),
        const SizedBox(width: 16),
        _buildStatCard(context.translate('successful_referrals'), '$_successfulReferrals', Icons.check_circle_outline, Colors.green, isDark),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey[900] : Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 8),
            Text(value, style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87)),
            Text(label, style: GoogleFonts.almarai(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildHowItWorks(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.translate('referral_steps_title'), style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)),
        const SizedBox(height: 16),
        _buildStepItem(1, context.translate('step1'), isDark),
        _buildStepItem(2, context.translate('step2'), isDark),
        _buildStepItem(3, context.translate('step3'), isDark),
      ],
    );
  }

  Widget _buildStepItem(int step, String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 10,
            backgroundColor: Colors.orange,
            child: Text(step.toString(), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.white70 : Colors.black87, height: 1.4))),
        ],
      ),
    );
  }

  Widget _buildReferralCodeSection(bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.orange.withOpacity(0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Text(context.translate('your_referral_code'), style: GoogleFonts.almarai(fontSize: 14, color: Colors.grey)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
            decoration: BoxDecoration(
              color: isDark ? Colors.black26 : Colors.grey.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
            ),
            child: Text(
              _referralCode,
              style: GoogleFonts.cairo(fontSize: 28, fontWeight: FontWeight.bold, color: AppTheme.primaryColor, letterSpacing: 2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        ElevatedButton.icon(
          onPressed: _copyToClipboard,
          icon: const Icon(Icons.copy_rounded, color: Colors.white),
          label: Text(context.translate('copy_code'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white)),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orange,
            minimumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _shareReferral,
          icon: const Icon(Icons.share_rounded, color: AppTheme.primaryColor),
          label: Text(context.translate('share_with_friends'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.primaryColor)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppTheme.primaryColor, width: 1.5),
            minimumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
        ),
      ],
    );
  }
}
