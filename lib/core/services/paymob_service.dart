import 'package:flutter/material.dart';
import 'package:paymob_flutter/paymob_flutter.dart';

class PaymobService {
  /// هذه هي الوظيفة التي تفتح واجهة إدخال البطاقة داخل التطبيق
  /// وتحتاج إلى الـ paymentKey الذي سنقوم بجلبه لاحقاً
  static Future<void> payWithCard({
    required BuildContext context,
    required String paymentKey,
    required Function(PaymobResponse) onResult,
  }) async {
    try {
      // استدعاء واجهة الدفع من الـ SDK الرسمي
      final PaymobResponse response = await PaymobFlutter.instance.presentPayWithCard(
        context,
        paymentKey: paymentKey,
      );

      // تمرير النتيجة للدالة المستدعاة للتعامل مع النجاح أو الفشل
      onResult(response);
      
    } catch (e) {
      debugPrint("Paymob SDK Error: $e");
      // في حال حدوث خطأ تقني في فتح الواجهة
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("خطأ في تشغيل بوابة الدفع: $e")),
      );
    }
  }
}
