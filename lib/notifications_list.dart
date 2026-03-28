import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class NotificationsListScreen extends StatefulWidget {
  const NotificationsListScreen({super.key});

  @override
  State<NotificationsListScreen> createState() => _NotificationsListScreenState();
}

class _NotificationsListScreenState extends State<NotificationsListScreen> {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  List<String> _readIds = [];

  @override
  void initState() {
    super.initState();
    _loadReadStatus();
  }

  Future<void> _loadReadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _readIds = prefs.getStringList('read_notifications') ?? [];
    });
  }

  Future<void> _markAsRead(String msgId) async {
    if (_readIds.contains(msgId)) return;
    final prefs = await SharedPreferences.getInstance();
    _readIds.add(msgId);
    await prefs.setStringList('read_notifications', _readIds);
    setState(() {});
  }

  Future<void> _markAllAsRead(List<QueryDocumentSnapshot> docs) async {
    final prefs = await SharedPreferences.getInstance();
    for (var doc in docs) {
      final data = doc.data() as Map<String, dynamic>;
      final msgId = data['messageId'] ?? doc.id;
      if (!_readIds.contains(msgId)) {
        _readIds.add(msgId);
      }
    }
    await prefs.setStringList('read_notifications', _readIds);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.grey[50],
      appBar: AppBar(
        title: Text(context.translate('notifications'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        centerTitle: true,
      ),
      body: uid == null
          ? Center(child: Text(context.translate('login_required')))
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('notifications')
                  .where('target', whereIn: [uid, 'all', 'drivers_topic', 'Driver', 'Driver_$uid'])
                  .orderBy('createdAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('${context.translate('error')}: ${snapshot.error}'));
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snapshot.data?.docs ?? [];

                if (docs.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.notifications_off_outlined, size: 80, color: Colors.grey[300]),
                        const SizedBox(height: 16),
                        Text(context.translate('no_notifications_yet'), style: GoogleFonts.almarai(color: Colors.grey)),
                      ],
                    ),
                  );
                }

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('${context.translate('you_have')} (${docs.where((d) => !_readIds.contains((d.data() as Map)['messageId'] ?? d.id)).length}) ${context.translate('unread_notifications')}', 
                            style: GoogleFonts.almarai(fontSize: 12, color: Colors.grey)),
                          TextButton(
                            onPressed: () => _markAllAsRead(docs),
                            child: Text(context.translate('read_all'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          final msgId = data['messageId'] ?? doc.id;
                          final bool isRead = _readIds.contains(msgId);
                          final DateTime? date = (data['createdAt'] as Timestamp?)?.toDate();

                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: isDark 
                                  ? (isRead ? Colors.grey[900] : Colors.blueGrey[900]) 
                                  : (isRead ? Colors.white : Colors.orange[50]),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: isRead ? Colors.transparent : AppTheme.accentColor.withOpacity(0.3),
                              ),
                            ),
                            child: ListTile(
                              onTap: () => _markAsRead(msgId),
                              leading: CircleAvatar(
                                backgroundColor: AppTheme.primaryColor.withOpacity(isRead ? 0.5 : 1.0),
                                child: const Icon(Icons.notifications, color: Colors.white, size: 20),
                              ),
                              title: Text(
                                data['title'] ?? '', 
                                style: GoogleFonts.cairo(
                                  fontWeight: isRead ? FontWeight.normal : FontWeight.bold, 
                                  fontSize: 14,
                                  color: isDark ? Colors.white : Colors.black87,
                                )
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 4),
                                  Text(
                                    data['body'] ?? '', 
                                    style: GoogleFonts.almarai(fontSize: 12, color: isDark ? Colors.white70 : Colors.black54),
                                  ),
                                  if (date != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        DateFormat('yyyy/MM/dd HH:mm').format(date), 
                                        style: const TextStyle(fontSize: 10, color: Colors.grey),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}
