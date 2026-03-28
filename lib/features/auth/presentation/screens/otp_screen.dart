import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:go_router/go_router.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/routes/app_routes.dart';
import 'package:naqledriver/core/services/notification_service.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class OtpScreen extends StatefulWidget {
  final String verificationId;
  final String phoneNumber;

  const OtpScreen({
    super.key,
    required this.verificationId,
    required this.phoneNumber,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final TextEditingController _otpController = TextEditingController();
  bool _isLoading = false;
  late String _currentVerificationId;
  StreamSubscription<User?>? _authStateSubscription;

  Timer? _timer;
  int _secondsRemaining = 60;
  bool _canResend = false;

  @override
  void initState() {
    super.initState();
    _currentVerificationId = widget.verificationId;
    _startTimer();

    // الاستماع لحالة تسجيل الدخول لتوجيه المستخدم فور نجاح العملية
    _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        _handleSuccessLogin(user.uid);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _authStateSubscription?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  void _startTimer() {
    setState(() {
      _secondsRemaining = 60;
      _canResend = false;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        if (mounted) setState(() => _secondsRemaining--);
      } else {
        if (mounted) setState(() => _canResend = true);
        _timer?.cancel();
      }
    });
  }

  Future<void> _handleSuccessLogin(String uid) async {
    if (!mounted) return;
    
    // تأكدنا من أن الـ Loading لا يعيق تنفيذ الدالة
    setState(() => _isLoading = true);

    try {
      final driverDoc = await FirebaseFirestore.instance.collection('drivers').doc(uid).get();

      if (!mounted) return;

      if (driverDoc.exists) {
        await NotificationService.updateToken();
        
        final data = driverDoc.data() ?? {};
        final bool isApproved = data['isApproved'] ?? false;
        
        // التحقق من الإسم كما أكدت أنت
        final bool hasInfo = data.containsKey('fullName') && data['fullName'].toString().isNotEmpty;

        if (hasInfo) {
          if (isApproved) {
            context.go(AppRoutes.dashboard);
          } else {
            context.go(AppRoutes.pending);
          }
        } else {
          context.go(AppRoutes.registration);
        }
      } else {
        context.go(AppRoutes.registration);
      }

    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.translate('error_fetching_data')}: $e')),
        );
      }
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpController.text.trim();
    if (otp.isEmpty || otp.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('invalid_otp'))));
      return;
    }

    setState(() => _isLoading = true);

    try {
      PhoneAuthCredential credential = PhoneAuthProvider.credential(
        verificationId: _currentVerificationId,
        smsCode: otp,
      );

      // تسجيل الدخول بالرمز
      await FirebaseAuth.instance.signInWithCredential(credential);
      
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        String message = context.translate('invalid_otp_error');
        if (e.code == 'invalid-verification-code') message = context.translate('wrong_otp');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.translate('error')}: $e')));
      }
    }
  }

  Future<void> _resendCode() async {
    setState(() => _isLoading = true);
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: widget.phoneNumber,
        verificationCompleted: (PhoneAuthCredential credential) async {
          await FirebaseAuth.instance.signInWithCredential(credential);
        },
        verificationFailed: (FirebaseAuthException e) {
          if (mounted) {
            setState(() => _isLoading = false);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.translate('send_failed')}: ${e.message}')));
          }
        },
        codeSent: (String verId, int? resendToken) {
          if (mounted) {
            setState(() {
              _currentVerificationId = verId;
              _isLoading = false;
            });
            _startTimer();
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('code_resent_success'))));
          }
        },
        codeAutoRetrievalTimeout: (String verId) {
          if (mounted) setState(() => _isLoading = false);
        },
      );
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryColor,
      appBar: AppBar(
        title: Text(context.translate('phone_verification'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              Center(
                child: Image.asset(
                  'assets/images/logo3.png',
                  height: 100,
                  errorBuilder: (context, error, stackTrace) => const Icon(Icons.local_shipping, size: 60, color: AppTheme.accentColor),
                ),
              ),
              const SizedBox(height: 30),
              Text(context.translate('enter_code_sent_to'), style: GoogleFonts.almarai(fontSize: 16, color: Colors.white.withOpacity(0.8)), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(widget.phoneNumber, style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white), textAlign: TextAlign.center, textDirection: TextDirection.ltr),
              const SizedBox(height: 48),
              TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 6,
                style: GoogleFonts.cairo(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 8, color: Colors.black),
                decoration: InputDecoration(
                  filled: true, fillColor: Colors.white, hintText: '------', counterText: "",
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 32),
              _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.accentColor))
                  : ElevatedButton(
                onPressed: _verifyOtp,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.accentColor, foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 56), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                ),
                child: Text(context.translate('verify_and_login'), style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 32),
              Center(
                child: _canResend
                    ? TextButton(onPressed: _isLoading ? null : _resendCode, child: Text(context.translate('resend_code_question'), style: GoogleFonts.almarai(color: AppTheme.accentColor, fontWeight: FontWeight.bold, fontSize: 16)))
                    : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(context.translate('resend_code_in'), style: GoogleFonts.almarai(color: Colors.white70)),
                  const SizedBox(width: 4),
                  Text('00:${_secondsRemaining.toString().padLeft(2, '0')}', style: GoogleFonts.almarai(color: AppTheme.accentColor, fontWeight: FontWeight.bold)),
                ]),
              ),
              const SizedBox(height: 24),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(context.translate('change_phone_question'), style: GoogleFonts.almarai(color: Colors.white70, decoration: TextDecoration.underline, decorationColor: Colors.white70))),
            ],
          ),
        ),
      ),
    );
  }
}
