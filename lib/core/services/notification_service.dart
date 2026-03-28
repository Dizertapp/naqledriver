import 'dart:async';
import 'dart:convert';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../features/home/data/models/order_model.dart';
import '../../features/home/presentation/screens/order_details_screen.dart';
import '../routes/app_routes.dart';

@pragma('vm:entry-point')
class NotificationService {
  static final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotificationsPlugin = FlutterLocalNotificationsPlugin();
  static final AudioPlayer _audioPlayer = AudioPlayer();

  static const String _onlineChannelId = 'online_status_channel';
  static const int _onlineNotificationId = 888;

  static const String _newOrderChannelId = 'driver_new_order_channel';
  static const String _walletChannelId = 'driver_wallet_channel';
  static const String _cancelChannelId = 'driver_cancel_channel';
  static const String _adminChannelId = 'admin_notifications_channel';

  @pragma('vm:entry-point')
  static Future<void> initialize() async {
    await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      criticalAlert: true,
    );

    const AndroidInitializationSettings initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initializationSettings = InitializationSettings(android: initializationSettingsAndroid);
    
    await _localNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        _handleNotificationClick(response.payload);
      },
    );

    final androidPlugin = _localNotificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await _createChannel(androidPlugin, _newOrderChannelId, 'طلبات جديدة', 'driver_new_order');
      await _createChannel(androidPlugin, _walletChannelId, 'المحفظة والأرباح', 'driver_money_in');
      await _createChannel(androidPlugin, _cancelChannelId, 'إلغاء الطلبات', 'driver_order_cancelled');
      await _createChannel(androidPlugin, _adminChannelId, 'تنبيهات الإدارة', 'admin_alert');
      
      await androidPlugin.createNotificationChannel(const AndroidNotificationChannel(
        _onlineChannelId,
        'حالة الاتصال',
        description: 'إشعار يوضح أنك مستعد لاستقبال الطلبات',
        importance: Importance.low,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      ));
    }

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      _showLocalNotification(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleNotificationClick(jsonEncode(message.data));
    });

    updateToken();
  }

  @pragma('vm:entry-point')
  static Future<void> _createChannel(AndroidFlutterLocalNotificationsPlugin plugin, String id, String name, String sound) async {
    await plugin.createNotificationChannel(AndroidNotificationChannel(
      id, name,
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(sound),
      enableVibration: true,
    ));
  }

  @pragma('vm:entry-point')
  static Future<void> showGenericNotification({required String title, required String body, String? type}) async {
    await _localNotificationsPlugin.show(
      DateTime.now().millisecond,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _adminChannelId, 'تنبيهات',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          sound: const RawResourceAndroidNotificationSound('admin_alert'),
        ),
      ),
      payload: type != null ? jsonEncode({'type': type}) : null,
    );
  }

  @pragma('vm:entry-point')
  static Future<void> _showLocalNotification(RemoteMessage message) async {
    RemoteNotification? notification = message.notification;
    Map<String, dynamic> data = message.data;
    String type = data['type'] ?? '';
    String channelId = data['android_channel_id'] ?? _adminChannelId;

    if (type == 'wallet') playWalletSound();
    if (type == 'order') startOrderSound(); 

    // التعرف على تنبيه الدفع وإظهار Snackbar داخلي إذا كان التطبيق مفتوحاً
    if (notification != null && (notification.title?.contains('تم الدفع') == true || notification.body?.contains('تم الدفع') == true)) {
      final context = AppRoutes.router.configuration.navigatorKey.currentContext;
      if (context != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(notification.body ?? 'تم دفع مبلغ الطلب بنجاح! 💳', style: GoogleFonts.almarai()),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }

    if (notification != null) {
      await _localNotificationsPlugin.show(
        notification.hashCode,
        notification.title,
        notification.body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channelId, 
            'Notifications',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            sound: RawResourceAndroidNotificationSound(_getSoundName(channelId)),
          ),
        ),
        payload: jsonEncode(data),
      );
    }
  }

  @pragma('vm:entry-point')
  static String _getSoundName(String channelId) {
    if (channelId == _newOrderChannelId) return 'driver_new_order';
    if (channelId == _walletChannelId) return 'driver_money_in';
    if (channelId == _cancelChannelId) return 'driver_order_cancelled';
    return 'admin_alert';
  }

  @pragma('vm:entry-point')
  static Future<void> playWalletSound() async {
    try {
      final AudioPlayer player = AudioPlayer();
      await player.play(AssetSource('audios/driver_money_in.mp3'));
    } catch (e) { debugPrint("Error playing wallet sound: $e"); }
  }

  @pragma('vm:entry-point')
  static Future<void> startOrderSound() async {
    try {
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.play(AssetSource('audios/driver_new_order.mp3'));
    } catch (e) { debugPrint("Error playing order sound: $e"); }
  }

  @pragma('vm:entry-point')
  static Future<void> stopOrderSound() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.setReleaseMode(ReleaseMode.release);
    } catch (e) { debugPrint("Error stopping sound: $e"); }
  }

  @pragma('vm:entry-point')
  static void _handleNotificationClick(String? payload) async {
    if (payload == null) return;
    try {
      Map<String, dynamic> data = jsonDecode(payload);
      String? type = data['type'];
      String? orderId = data['orderId'];

      if (type == 'order' && orderId != null) {
        startOrderSound();
        final doc = await FirebaseFirestore.instance.collection('orders').doc(orderId).get();
        if (doc.exists) {
          final order = OrderModel.fromFirestore(doc);
          final context = AppRoutes.router.configuration.navigatorKey.currentContext;
          if (context != null) {
            Navigator.push(context, MaterialPageRoute(builder: (context) => OrderDetailsScreen(order: order)));
          }
        }
      } else if (type == 'wallet') {
        AppRoutes.router.go(AppRoutes.dashboard);
      }
    } catch (e) { debugPrint("Error handling click: $e"); }
  }

  @pragma('vm:entry-point')
  static Future<void> updateToken() async {
    try {
      String? token = await _firebaseMessaging.getToken();
      final user = FirebaseAuth.instance.currentUser;
      if (token != null && user != null) {
        await FirebaseFirestore.instance.collection('drivers').doc(user.uid).set(
          {'fcmToken': token},
          SetOptions(merge: true),
        );
      }
    } catch (e) { debugPrint("Error updating token: $e"); }
  }

  @pragma('vm:entry-point')
  static Future<void> requestPermission() async {
    await _firebaseMessaging.requestPermission(alert: true, badge: true, sound: true);
  }

  @pragma('vm:entry-point')
  static Future<void> showOnlineStatusNotification() async {
    const AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      _onlineChannelId,
      'حالة الاتصال',
      channelDescription: 'أنت متصل الآن وجاهز لاستقبال الطلبات',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      showWhen: false,
      icon: '@mipmap/ic_launcher',
      color: Color(0xFF4CAF50),
      category: AndroidNotificationCategory.service,
    );

    const NotificationDetails platformChannelSpecifics =
        NotificationDetails(android: androidPlatformChannelSpecifics);

    await _localNotificationsPlugin.show(
      _onlineNotificationId,
      'أنت متصل الآن 🟢',
      'التطبيق يعمل في الخلفية وجاهز لاستقبال الطلبات الجديدة',
      platformChannelSpecifics,
    );
  }

  @pragma('vm:entry-point')
  static Future<void> clearOnlineStatusNotification() async {
    await _localNotificationsPlugin.cancel(_onlineNotificationId);
  }

  @pragma('vm:entry-point')
  static Future<void> onBackgroundMessage(RemoteMessage message) async {
  }
}
