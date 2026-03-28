import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  void _openWhatsapp() async {
    final url = Uri.parse('https://wa.me/966500000000'); 
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final List<Map<String, String>> faqs = [
      {
        'q': context.translate('q1'),
        'a': context.translate('a1')
      },
      {
        'q': context.translate('q2'),
        'a': context.translate('a2')
      },
      {
        'q': context.translate('q3'),
        'a': context.translate('a3')
      },
      {
        'q': context.translate('q4'),
        'a': context.translate('a4')
      },
      {
        'q': context.translate('q5'),
        'a': context.translate('a5')
      },
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(context.translate('support'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Text(context.translate('support_welcome'), textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Text(context.translate('support_msg'), textAlign: TextAlign.center, style: GoogleFonts.almarai(color: Colors.grey[600])),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _openWhatsapp,
                      icon: const Icon(Icons.chat, color: Colors.white),
                      label: Text(context.translate('contact_whatsapp'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
            Text(context.translate('faqs'), style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            ...faqs.map((faq) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: ExpansionTile(
                title: Text(faq['q']!, style: GoogleFonts.almarai(fontWeight: FontWeight.bold, fontSize: 14)),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(faq['a']!, style: GoogleFonts.almarai(height: 1.5, color: Colors.grey[600])),
                  ),
                ],
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: isDark ? Colors.white10 : Colors.grey[200]!)),
                collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: isDark ? Colors.white10 : Colors.grey[200]!)),
              ),
            )).toList(),
          ],
        ),
      ),
    );
  }
}
