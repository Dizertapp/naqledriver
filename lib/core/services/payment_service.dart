import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';

class PaymentService {
  // ملاحظة: في بيئة الإنتاج، انقل هذه المفاتيح لملف إعدادات آمن أو جلبها من Firebase Remote Config
  static const String _apiKey = "أدخل_مفتاح_API_التجريبي_هنا"; 
  static const String _iframeId = "أدخل_رقم_IFRAME_التجريبي"; 
  static const String _integrationIdCard = "أدخل_رقم_تكامل_البطاقات_التجريبي";

  static Future<String?> getPaymentKey({
    required double amount,
    required String firstName,
    required String lastName,
    required String email,
    required String phone,
  }) async {
    try {
      // 1. Authentication Request
      final authResponse = await http.post(
        Uri.parse('https://accept.paymob.com/api/auth/tokens'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'api_key': _apiKey}),
      );
      final authToken = jsonDecode(authResponse.body)['token'];

      // 2. Order Registration
      final orderResponse = await http.post(
        Uri.parse('https://accept.paymob.com/api/ecommerce/orders'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'auth_token': authToken,
          'delivery_needed': 'false',
          'amount_cents': (amount * 100).toInt().toString(),
          'currency': 'SAR',
          'items': [],
        }),
      );
      final orderId = jsonDecode(orderResponse.body)['id'];

      // 3. Payment Key Generation
      final paymentKeyResponse = await http.post(
        Uri.parse('https://accept.paymob.com/api/acceptance/payment_keys'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'auth_token': authToken,
          'amount_cents': (amount * 100).toInt().toString(),
          'expiration': 3600,
          'order_id': orderId.toString(),
          'billing_data': {
            'apartment': 'NA',
            'email': email,
            'floor': 'NA',
            'first_name': firstName,
            'street': 'NA',
            'building': 'NA',
            'phone_number': phone,
            'shipping_method': 'NA',
            'postal_code': 'NA',
            'city': 'NA',
            'country': 'SA',
            'last_name': lastName,
            'state': 'NA',
          },
          'currency': 'SAR',
          'integration_id': _integrationIdCard,
        }),
      );

      return jsonDecode(paymentKeyResponse.body)['token'];
    } catch (e) {
      debugPrint("Payment Error: $e");
      return null;
    }
  }

  static String getPaymentIframeUrl(String paymentKey) {
    return "https://accept.paymob.com/api/acceptance/iframes/$_iframeId?payment_token=$paymentKey";
  }
}
