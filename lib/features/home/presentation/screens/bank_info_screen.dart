import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class BankInfoScreen extends StatefulWidget {
  const BankInfoScreen({super.key});

  @override
  State<BankInfoScreen> createState() => _BankInfoScreenState();
}

class _BankInfoScreenState extends State<BankInfoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _bankNameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _ibanController = TextEditingController();
  final _accountHolderController = TextEditingController();
  
  bool _isLoading = true;
  bool _isSaved = false;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _loadBankData();
  }

  Future<void> _loadBankData() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      final doc = await FirebaseFirestore.instance.collection('drivers').doc(uid).get();
      if (doc.exists && doc.data()?.containsKey('bankInfo') == true) {
        final data = doc.data()!['bankInfo'] as Map<String, dynamic>;
        _bankNameController.text = data['bankName'] ?? '';
        _accountNumberController.text = data['accountNumber'] ?? '';
        _ibanController.text = data['iban'] ?? '';
        _accountHolderController.text = data['accountHolder'] ?? '';
        _isSaved = true;
      }
    }
    setState(() => _isLoading = false);
  }

  Future<void> _saveData() async {
    if (!_formKey.currentState!.validate()) return;

    bool confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.translate('confirm_save'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        content: Text(context.translate('bank_info_lock_msg'), style: GoogleFonts.almarai()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.translate('cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(context.translate('confirm'))),
        ],
      ),
    ) ?? false;

    if (!confirm) return;

    setState(() => _isProcessing = true);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      await FirebaseFirestore.instance.collection('drivers').doc(uid).update({
        'bankInfo': {
          'bankName': _bankNameController.text.trim(),
          'accountNumber': _accountNumberController.text.trim(),
          'iban': _ibanController.text.trim(),
          'accountHolder': _accountHolderController.text.trim(),
          'updatedAt': FieldValue.serverTimestamp(),
        }
      });
      setState(() {
        _isSaved = true;
        _isProcessing = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('bank_info_saved_success'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.translate('bank_info'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isSaved)
                    Container(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 24),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.orange.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline, color: Colors.orange),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              context.translate('cannot_edit_bank_info'),
                              style: GoogleFonts.almarai(fontSize: 13, color: isDark ? Colors.orange[200] : Colors.orange[800]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  _buildTextField(context.translate('bank_name'), _bankNameController, Icons.account_balance, _isSaved),
                  const SizedBox(height: 16),
                  _buildTextField(context.translate('account_number'), _accountNumberController, Icons.numbers, _isSaved),
                  const SizedBox(height: 16),
                  _buildTextField(context.translate('iban'), _ibanController, Icons.credit_card, _isSaved),
                  const SizedBox(height: 16),
                  _buildTextField(context.translate('account_holder'), _accountHolderController, Icons.person, _isSaved),
                  const SizedBox(height: 40),
                  if (!_isSaved)
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _isProcessing ? null : _saveData,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                        ),
                        child: _isProcessing 
                          ? const CircularProgressIndicator(color: Colors.white)
                          : Text(context.translate('save_data'), style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _buildTextField(String label, TextEditingController controller, IconData icon, bool readOnly) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          readOnly: readOnly,
          validator: (value) => value == null || value.isEmpty ? context.translate('required') : null,
          decoration: InputDecoration(
            prefixIcon: Icon(icon, color: AppTheme.primaryColor),
            filled: true,
            fillColor: readOnly ? Colors.grey.withOpacity(0.1) : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }
}
