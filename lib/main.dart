import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_notifier.dart';
import 'core/routes/app_routes.dart';
import 'core/services/notification_service.dart';
import 'core/providers/language_provider.dart';
import 'core/localization/app_localizations.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await NotificationService.initialize();
  FirebaseMessaging.onBackgroundMessage(NotificationService.onBackgroundMessage);
  
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeNotifier()),
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
      ],
      child: const NaqleDriverApp(),
    ),
  );
}

class NaqleDriverApp extends StatefulWidget {
  const NaqleDriverApp({super.key});

  @override
  State<NaqleDriverApp> createState() => _NaqleDriverAppState();
}

class _NaqleDriverAppState extends State<NaqleDriverApp> {
  StreamSubscription<DocumentSnapshot>? _driverSub;

  @override
  void initState() {
    super.initState();
    _setupAuthListener();
  }

  @override
  void dispose() {
    _driverSub?.cancel();
    super.dispose();
  }

  void _setupAuthListener() {
    FirebaseAuth.instance.authStateChanges().listen((user) {
      _driverSub?.cancel();
      if (user != null) {
        _listenToDriverChanges(user.uid);
      }
    });
  }

  void _listenToDriverChanges(String uid) {
    _driverSub = FirebaseFirestore.instance
        .collection('drivers')
        .doc(uid)
        .snapshots()
        .listen((snapshot) async {
      
      final String currentLocation = AppRoutes.router.routerDelegate.currentConfiguration.last.matchedLocation;

      // إذا لم يكن المستند موجوداً، وأنت في صفحة الـ OTP، فسيتم توجيهك للتسجيل من هناك
      if (!snapshot.exists) {
        return;
      }

      final data = snapshot.data() as Map<String, dynamic>?;
      if (data == null) return;

      // تحديث التوكن لضمان عمل الإشعارات دائماً
      final String? currentToken = await FirebaseMessaging.instance.getToken();
      if (data['fcmToken'] != currentToken && currentToken != null) {
        FirebaseFirestore.instance.collection('drivers').doc(uid).update({'fcmToken': currentToken});
      }

      final bool isApproved = data['isApproved'] ?? false;
      final bool isBlocked = data['isBlocked'] ?? false;
      // التحقق من أن السائق لديه بيانات أساسية (اسم أو رقم هوية)
      final bool hasBasicInfo = (data.containsKey('fullName') && data['fullName'].toString().isNotEmpty) || 
                                (data.containsKey('idNumber') && data['idNumber'].toString().isNotEmpty);

      // --- منطق التوجيه الذكي ---
      
      if (isBlocked && currentLocation != AppRoutes.blocked) {
        AppRoutes.router.go(AppRoutes.blocked);
        return;
      }

      if (hasBasicInfo) {
        if (isApproved) {
          // إذا كان مفعلاً، وجهه للوحة التحكم من أي صفحة "دخول" أو "انتظار"
          if (currentLocation == AppRoutes.login || 
              currentLocation == AppRoutes.registration || 
              currentLocation == AppRoutes.pending ||
              currentLocation == '/otp') {
            AppRoutes.router.go(AppRoutes.dashboard);
          }
        } else {
          // إذا لم يكن مفعلاً، وجهه لصفحة الانتظار
          if (currentLocation != AppRoutes.pending && 
              currentLocation != AppRoutes.registration && 
              currentLocation != AppRoutes.login &&
              currentLocation != AppRoutes.splash) {
            AppRoutes.router.go(AppRoutes.pending);
          }
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeNotifier, LanguageProvider>(
      builder: (context, themeNotifier, languageProvider, child) {
        return MaterialApp.router(
          title: 'Naqle Driver',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: ThemeData.dark().copyWith(
            scaffoldBackgroundColor: Colors.black,
            primaryColor: AppTheme.primaryColor,
          ),
          themeMode: themeNotifier.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          routerConfig: AppRoutes.router,
          locale: languageProvider.appLocale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            appLocalizationsDelegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        );
      },
    );
  }
}
