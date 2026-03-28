import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/otp_screen.dart';
import '../../features/auth/presentation/screens/registration_screen.dart';
import '../../features/auth/presentation/screens/pending_approval_screen.dart';
import '../../features/auth/presentation/screens/blocked_account_screen.dart';
import '../../features/home/presentation/screens/dashboard_screen.dart';
import '../../features/splash/presentation/screens/splash_screen.dart';

class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String registration = '/registration';
  static const String pending = '/pending';
  static const String blocked = '/blocked';
  static const String dashboard = '/';

  static final router = GoRouter(
    initialLocation: splash,
    routes: [
      GoRoute(
        path: splash,
        builder: (context, state) => const SplashScreenWidget(),
      ),
      GoRoute(
        path: login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: registration,
        builder: (context, state) => const DriverRegistrationScreen(),
      ),
      GoRoute(
        path: pending,
        builder: (context, state) => const PendingApprovalScreen(),
      ),
      GoRoute(
        path: blocked,
        builder: (context, state) => const BlockedAccountScreen(),
      ),
      GoRoute(
        path: dashboard,
        builder: (context, state) => const DashboardScreen(),
      ),
    ],
  );
}
