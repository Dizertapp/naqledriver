import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lottie/lottie.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_theme.dart';

class SplashScreenWidget extends StatefulWidget {
  const SplashScreenWidget({super.key});

  @override
  State<SplashScreenWidget> createState() => _SplashScreenWidgetState();
}

class _SplashScreenWidgetState extends State<SplashScreenWidget> with TickerProviderStateMixin {
  late final AnimationController _lottieController;
  late final AnimationController _contentOpacityController;
  late final Animation<double> _contentOpacity;
  
  String _displayedText = "";

  @override
  void initState() {
    super.initState();
    
    _lottieController = AnimationController(vsync: this);
    
    _contentOpacityController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _contentOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(_contentOpacityController);

    _requestLocationPermission();
    _timerLogic();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_displayedText.isEmpty) {
      _startTypewriterAnimation();
    }
  }

  Future<void> _requestLocationPermission() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }
    
    if (permission == LocationPermission.deniedForever) return;
    await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
  }

  void _startTypewriterAnimation() async {
    String part1 = context.translate('splash_msg_part1');
    for (int i = 0; i <= part1.length; i++) {
      await Future.delayed(const Duration(milliseconds: 50));
      if (mounted) setState(() => _displayedText = part1.substring(0, i));
    }
    await Future.delayed(const Duration(milliseconds: 300));
    String part2 = context.translate('splash_msg_part2');
    for (int i = 1; i <= part2.length; i++) {
      await Future.delayed(const Duration(milliseconds: 40));
      if (mounted) setState(() => _displayedText = part1 + part2.substring(0, i));
    }
  }

  void _timerLogic() async {
    await Future.delayed(const Duration(milliseconds: 3500));
    if (mounted) _contentOpacityController.forward();
    await Future.delayed(const Duration(milliseconds: 500));
    _navigateToNext();
  }

  Future<void> _navigateToNext() async {
    if (!mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    
    if (user != null) {
      try {
        final doc = await FirebaseFirestore.instance.collection('drivers').doc(user.uid).get();
        if (!mounted) return;

        if (doc.exists) {
          final data = doc.data() ?? {};
          final bool isApproved = data['isApproved'] ?? false;
          final bool isBlocked = data['isBlocked'] ?? false;
          final bool hasInfo = data.containsKey('fullName') && data['fullName'].toString().isNotEmpty;

          if (isBlocked) {
            context.go(AppRoutes.blocked);
            return;
          }

          if (hasInfo) {
            if (isApproved) {
              context.go(AppRoutes.dashboard);
            } else {
              context.go(AppRoutes.pending);
            }
          } else {
            // الحساب موجود كرقم جوال ولكن لا توجد بيانات مسجلة
            context.go(AppRoutes.registration);
          }
        } else {
          // الرقم مسجل في Auth ولكن لا يوجد له مستند في Firestore
          context.go(AppRoutes.registration);
        }
      } catch (e) {
        if (mounted) context.go(AppRoutes.login);
      }
    } else {
      context.go(AppRoutes.login);
    }
  }

  @override
  void dispose() {
    _lottieController.dispose();
    _contentOpacityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A237E),
      body: AnimatedBuilder(
        animation: _contentOpacity,
        builder: (context, child) => Opacity(opacity: _contentOpacity.value, child: child),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Lottie.asset(
                'assets/jsons/TRUCK_Loading.json',
                controller: _lottieController,
                width: 280, height: 280,
                onLoaded: (composition) {
                  _lottieController..duration = composition.duration..repeat();
                },
              ),
              const SizedBox(height: 40),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(_displayedText, textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 24, color: Colors.white, fontWeight: FontWeight.bold))),
            ],
          ),
        ),
      ),
    );
  }
}
