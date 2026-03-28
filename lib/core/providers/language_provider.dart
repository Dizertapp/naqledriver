import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class LanguageProvider extends ChangeNotifier {
  Locale _appLocale = const Locale('ar');
  Locale get appLocale => _appLocale;

  LanguageProvider() {
    _loadLanguage();
  }

  void _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    String languageCode = prefs.getString('language_code') ?? 'ar';
    _appLocale = Locale(languageCode);
    notifyListeners();
  }

  Future<void> changeLanguage(Locale type) async {
    if (_appLocale == type) return;

    _appLocale = type;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('language_code', type.languageCode);
    
    // Update Firestore if user is logged in
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        await FirebaseFirestore.instance
            .collection('drivers')
            .doc(user.uid)
            .update({'language': type.languageCode});
      } catch (e) {
        debugPrint('Error updating language in Firestore: $e');
      }
    }
    
    notifyListeners();
  }
}
