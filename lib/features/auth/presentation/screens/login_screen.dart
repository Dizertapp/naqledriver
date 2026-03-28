import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';
import 'otp_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _phoneController = TextEditingController();
  bool _isLoading = false;

  Future<void> _verifyPhone() async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty || phone.length < 9) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.translate('invalid_phone'))),
      );
      return;
    }

    setState(() => _isLoading = true);

    String formattedPhone = phone;
    if (!phone.startsWith('+')) {
      if (phone.startsWith('0')) {
        formattedPhone = '+966${phone.substring(1)}';
      } else {
        formattedPhone = '+966$phone';
      }
    }

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: formattedPhone,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential credential) async {
          await FirebaseAuth.instance.signInWithCredential(credential);
        },
        verificationFailed: (FirebaseAuthException e) {
          setState(() => _isLoading = false);
          String errorMessage = context.translate('verification_failed');
          if (e.code == 'invalid-phone-number') errorMessage = context.translate('invalid_phone');
          if (e.code == 'too-many-requests') errorMessage = context.translate('too_many_requests');
          
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${context.translate('error')}: $errorMessage')),
          );
        },
        codeSent: (String verificationId, int? resendToken) {
          setState(() => _isLoading = false);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => OtpScreen(
                verificationId: verificationId,
                phoneNumber: formattedPhone,
              ),
            ),
          );
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          if (mounted) setState(() => _isLoading = false);
        },
      );
    } catch (e) {
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.translate('unexpected_error')}: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primaryColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 40),
              // Logo
              Center(
                child: Image.asset(
                  'assets/images/logo3.png',
                  height: 120,
                  errorBuilder: (context, error, stackTrace) => const Icon(
                    Icons.local_shipping,
                    size: 80,
                    color: AppTheme.accentColor,
                  ),
                ),
              ),
              const SizedBox(height: 40),
              Text(
                context.translate('welcome'),
                style: GoogleFonts.cairo(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                context.translate('login_msg'),
                style: GoogleFonts.almarai(
                  fontSize: 16,
                  color: Colors.white.withOpacity(0.8),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 48),
              Theme(
                data: Theme.of(context).copyWith(
                  inputDecorationTheme: AppTheme.lightTheme.inputDecorationTheme.copyWith(
                    fillColor: Colors.white.withOpacity(0.1),
                    hintStyle: GoogleFonts.almarai(color: Colors.white70),
                    prefixStyle: GoogleFonts.almarai(color: Colors.white),
                  ),
                ),
                child: TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textAlign: TextAlign.left,
                  textDirection: TextDirection.ltr,
                  style: GoogleFonts.almarai(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: context.translate('phone_hint'),
                    prefixText: '+966 ',
                    prefixStyle: GoogleFonts.almarai(color: Colors.white, fontSize: 16),
                    prefixIcon: const Icon(Icons.phone_android, color: AppTheme.accentColor),
                    helperText: context.translate('phone_helper'),
                    helperStyle: GoogleFonts.almarai(color: Colors.white70),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.accentColor))
                  : ElevatedButton(
                      onPressed: _verifyPhone,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.accentColor,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 56),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      ),
                      child: Text(
                        context.translate('send_otp'),
                        style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
              const SizedBox(height: 24),
              Text(
                context.translate('terms_msg'),
                style: GoogleFonts.almarai(fontSize: 12, color: Colors.white70),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
