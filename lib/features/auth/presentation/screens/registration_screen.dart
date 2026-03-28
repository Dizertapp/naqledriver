import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:naqledriver/core/theme/app_theme.dart';
import 'package:naqledriver/core/routes/app_routes.dart';
import 'package:naqledriver/core/localization/app_localizations.dart';

class DriverRegistrationScreen extends StatefulWidget {
  const DriverRegistrationScreen({super.key});

  @override
  State<DriverRegistrationScreen> createState() => _DriverRegistrationScreenState();
}

class _DriverRegistrationScreenState extends State<DriverRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _referralController = TextEditingController();

  final TextEditingController _plateArController = TextEditingController();
  final TextEditingController _plateEnController = TextEditingController();
  final TextEditingController _plateNumController = TextEditingController();

  final TextEditingController _contactController = TextEditingController();
  final TextEditingController _whatsappController = TextEditingController();

  String _nationality = 'سعودي';
  String _serviceScope = 'internal';
  bool _agreedToTerms = false;
  bool _isSubmitting = false;
  bool _isReferralValid = false;
  bool _isCheckingReferral = false;

  Map<String, dynamic>? _selectedVehicleType;
  List<Map<String, dynamic>> _vehicleTypes = [];
  bool _isLoadingTypes = true;

  final Map<String, File?> _images = {
    'profile': null, 'id_card': null, 'license': null, 'registration': null,
    'insurance': null, 'car_front': null, 'car_back': null, 'car_right': null,
    'car_left': null, 'plate': null,
  };

  @override
  void initState() {
    super.initState();
    _fetchVehicleTypes();
  }

  Future<void> _fetchVehicleTypes() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('vehicle_types')
          .orderBy('sortOrder')
          .get();
      setState(() {
        _vehicleTypes = snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
        _isLoadingTypes = false;
      });
    } catch (e) {
      setState(() => _isLoadingTypes = false);
    }
  }

  void _showReferralModal(bool success, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              success ? Icons.check_circle : Icons.error,
              color: success ? Colors.green : Colors.red,
              size: 60,
            ),
            const SizedBox(height: 20),
            Text(
              success ? context.translate('success') : context.translate('oops'),
              style: GoogleFonts.cairo(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.almarai(fontSize: 14, color: Colors.grey[700]),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: success ? Colors.green : Colors.grey[800],
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(context.translate('ok'), style: GoogleFonts.cairo(color: Colors.white)),
              ),
            )
          ],
        ),
      ),
    );
  }

  Future<void> _verifyReferralCode() async {
    String code = _referralController.text.trim().toUpperCase();
    if (code.isEmpty) return;

    setState(() => _isCheckingReferral = true);
    try {
      final query = await FirebaseFirestore.instance
          .collection('drivers')
          .where('referralCode', isEqualTo: code)
          .limit(1)
          .get();

      if (query.docs.isNotEmpty) {
        setState(() {
          _isReferralValid = true;
          _isCheckingReferral = false;
        });
        _showReferralModal(true, context.translate('referral_success'));
      } else {
        setState(() {
          _isReferralValid = false;
          _isCheckingReferral = false;
        });
        _showReferralModal(false, context.translate('referral_error'));
      }
    } catch (e) {
      setState(() => _isCheckingReferral = false);
    }
  }

  Future<void> _pickImage(String key) async {
    showModalBottomSheet(
      context: context,
      builder: (BuildContext context) {
        return SafeArea(
          child: Wrap(
            children: <Widget>[
              ListTile(leading: const Icon(Icons.photo_library), title: Text(context.translate('gallery')), onTap: () { _getImage(key, ImageSource.gallery); Navigator.pop(context); }),
              ListTile(leading: const Icon(Icons.photo_camera), title: Text(context.translate('camera')), onTap: () { _getImage(key, ImageSource.camera); Navigator.pop(context); }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _getImage(String key, ImageSource source) async {
    final XFile? image = await ImagePicker().pickImage(source: source, imageQuality: 70);
    if (image != null) setState(() => _images[key] = File(image.path));
  }

  Future<String?> _uploadFile(String key, String uid) async {
    if (_images[key] == null) return null;
    try {
      final ref = FirebaseStorage.instance.ref().child('drivers/$uid/$key.jpg');
      await ref.putFile(_images[key]!);
      return await ref.getDownloadURL();
    } catch (e) { return null; }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedVehicleType == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('select_category_err'))));
      return;
    }
    if (_images.values.any((element) => element == null)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('attach_all_images'))));
      return;
    }
    if (!_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.translate('agree_to_terms'))));
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;

      final Map<String, String> imageUrls = {};
      for (var key in _images.keys) {
        final url = await _uploadFile(key, uid);
        if (url != null) imageUrls[key] = url;
      }

      final batch = FirebaseFirestore.instance.batch();
      final driverRef = FirebaseFirestore.instance.collection('drivers').doc(uid);

      batch.set(driverRef, {
        'activeVehicleType': {
          'base_price': _selectedVehicleType!['base_price'],
          'name': _selectedVehicleType!['name'],
        },
        'carPlate': "${_plateArController.text.trim()} ${_plateNumController.text.trim()}",
        'carPlateDetails': {
          'arabic': _plateArController.text.trim(),
          'english': _plateEnController.text.trim(),
          'numbers': _plateNumController.text.trim(),
        },
        'completedOrdersCount': 0,
        'contactNumber': _contactController.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
        'driverId': uid,
        'fcmToken': '', 
        'fullName': _nameController.text.trim(),
        'hasCompletedFirstOrder': false,
        'idNumber': _idController.text.trim(),
        'images': imageUrls,
        'isApproved': false,
        'isOnline': false,
        'language': Localizations.localeOf(context).languageCode,
        'lastLocationUpdate': FieldValue.serverTimestamp(),
        'lastStatusUpdate': FieldValue.serverTimestamp(),
        'lastWalletUpdate': FieldValue.serverTimestamp(),
        'lat': 0.0,
        'lng': 0.0,
        'missedOrdersCount': 0,
        'nationality': _nationality,
        'phoneNumber': FirebaseAuth.instance.currentUser!.phoneNumber,
        'rating': 0.0,
        'ratingsCount': 0,
        'referralCode': uid.substring(0, 8).toUpperCase(),
        'updatedAt': FieldValue.serverTimestamp(),
        'vehicleType': {
          'base_price': _selectedVehicleType!['base_price'],
          'icon': _selectedVehicleType!['icon'],
          'name': _selectedVehicleType!['name'],
        },
        'walletBalance': 0.0,
        'whatsappNumber': _whatsappController.text.trim(),
        'referredBy': _isReferralValid ? _referralController.text.trim().toUpperCase() : null,
        'rejectionCount': 0,
        'selectedCategories': [_selectedVehicleType!['name']],
        'serviceScope': _serviceScope,
        'tier': {
          'bonus': 0,
          'color': '#BDBDBD',
          'name': 'جديد',
        },
        'totalEarnings': 0.0,
      });

      final walletRef = driverRef.collection('Wallet_states').doc();
      batch.set(walletRef, {
        'amount': 0.0,
        'balance_after': 0.0,
        'method': 'registration',
        'orderId': '',
        'timestamp': FieldValue.serverTimestamp(),
        'title': 'Opening Balance',
        'type': 'credit',
      });

      await batch.commit();

      if (mounted) context.go(AppRoutes.pending);
    } catch (e) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${context.translate('error')}: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.translate('new_reg'), style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
      ),
      body: _isSubmitting
          ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const CircularProgressIndicator(), const SizedBox(height: 16), Text(context.translate('submitting'))]))
          : SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle(context.translate('personal_info')),
              TextFormField(controller: _nameController, decoration: InputDecoration(labelText: context.translate('full_name')), validator: (v) => v!.isEmpty ? context.translate('required') : null),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: RadioListTile<String>(title: Text(context.translate('saudi')), value: 'سعودي', groupValue: _nationality, onChanged: (v) => setState(() => _nationality = v!))),
                Expanded(child: RadioListTile<String>(title: Text(context.translate('resident')), value: 'مقيم', groupValue: _nationality, onChanged: (v) => setState(() => _nationality = v!))),
              ]),
              TextFormField(controller: _idController, decoration: InputDecoration(labelText: context.translate('id_number')), keyboardType: TextInputType.number, validator: (v) => v!.isEmpty ? context.translate('required') : null),

              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('referral_optional')),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _referralController,
                      decoration: InputDecoration(
                        labelText: context.translate('referral_program'),
                        hintText: 'ABC12345',
                        suffixIcon: _isReferralValid ? const Icon(Icons.check_circle, color: Colors.green) : null,
                      ),
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setState(() => _isReferralValid = false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _isCheckingReferral
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : TextButton(onPressed: _verifyReferralCode, child: Text(context.translate('apply'), style: const TextStyle(fontWeight: FontWeight.bold))),
                ],
              ),

              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('service_scope')),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: Colors.grey[50], borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey[200]!)),
                child: Column(
                  children: [
                    RadioListTile<String>(
                      title: Text(context.translate('internal_only'), style: GoogleFonts.almarai(fontSize: 14)),
                      subtitle: Text(context.translate('internal_only_desc'), style: GoogleFonts.almarai(fontSize: 11)),
                      value: 'internal',
                      groupValue: _serviceScope,
                      activeColor: AppTheme.primaryColor,
                      onChanged: (v) => setState(() => _serviceScope = v!),
                    ),
                    const Divider(height: 1),
                    RadioListTile<String>(
                      title: Text(context.translate('both_scopes'), style: GoogleFonts.almarai(fontSize: 14)),
                      subtitle: Text(context.translate('both_scopes_desc'), style: GoogleFonts.almarai(fontSize: 11)),
                      value: 'both',
                      groupValue: _serviceScope,
                      activeColor: AppTheme.primaryColor,
                      onChanged: (v) => setState(() => _serviceScope = v!),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('contact_info')),
              TextFormField(controller: _contactController, decoration: InputDecoration(labelText: context.translate('contact_phone_customer'), hintText: '05xxxxxxxx'), keyboardType: TextInputType.phone, validator: (v) => v!.isEmpty ? context.translate('required') : null),
              const SizedBox(height: 16),
              TextFormField(controller: _whatsappController, decoration: InputDecoration(labelText: context.translate('whatsapp_customer'), hintText: '05xxxxxxxx'), keyboardType: TextInputType.phone, validator: (v) => v!.isEmpty ? context.translate('required') : null),

              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('car_plate_info')),
              Row(children: [
                Expanded(child: TextFormField(
                  controller: _plateArController,
                  decoration: InputDecoration(labelText: context.translate('plate_ar'), hintText: 'أ ب ج'),
                  textAlign: TextAlign.center,
                  inputFormatters: [PlateLetterFormatter()],
                  validator: (v) => v!.isEmpty ? context.translate('required') : null,
                )),
                const SizedBox(width: 8),
                Expanded(child: TextFormField(
                  controller: _plateEnController,
                  decoration: InputDecoration(labelText: context.translate('plate_en'), hintText: 'A B C'),
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [PlateLetterFormatter()],
                  validator: (v) => v!.isEmpty ? context.translate('required') : null,
                )),
              ]),
              const SizedBox(height: 12),
              TextFormField(controller: _plateNumController, decoration: InputDecoration(labelText: context.translate('plate_num'), hintText: '1234'), textAlign: TextAlign.center, keyboardType: TextInputType.number, validator: (v) => v!.isEmpty ? context.translate('required') : null),

              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('vehicle_info')),
              _isLoadingTypes
                  ? const Center(child: CircularProgressIndicator())
                  : DropdownButtonFormField<Map<String, dynamic>>(
                decoration: InputDecoration(labelText: context.translate('select_vehicle_type')),
                items: _vehicleTypes.map((type) => DropdownMenuItem(value: type, child: Row(children: [
                  if (type['icon'] != null) Image.network(type['icon'], width: 30, height: 30, errorBuilder: (_, __, ___) => const Icon(Icons.drive_eta)),
                  const SizedBox(width: 10), Text(type['name'] ?? ''),
                ]))).toList(),
                onChanged: (v) => setState(() => _selectedVehicleType = v),
                validator: (v) => v == null ? context.translate('required') : null,
              ),

              const SizedBox(height: 32),
              _buildSectionTitle(context.translate('docs_and_images')),
              _buildImagePickerItem('profile', context.translate('personal_photo')),
              _buildImagePickerItem('id_card', context.translate('id_photo')),
              _buildImagePickerItem('license', context.translate('license_photo')),
              _buildImagePickerItem('registration', context.translate('registration_photo')),
              _buildImagePickerItem('insurance', context.translate('insurance_photo')),
              const SizedBox(height: 24),
              _buildSectionTitle(context.translate('vehicle_photos')),
              Row(children: [ Expanded(child: _buildImagePickerItem('car_front', context.translate('front'))), const SizedBox(width: 8), Expanded(child: _buildImagePickerItem('car_back', context.translate('back'))) ]),
              Row(children: [ Expanded(child: _buildImagePickerItem('car_right', context.translate('right'))), const SizedBox(width: 8), Expanded(child: _buildImagePickerItem('car_left', context.translate('left'))) ]),
              _buildImagePickerItem('plate', context.translate('plate_photo')),
              const SizedBox(height: 32),
              CheckboxListTile(
                value: _agreedToTerms, onChanged: (v) => setState(() => _agreedToTerms = v!),
                title: Text(context.translate('terms_pledge'), style: GoogleFonts.almarai(fontSize: 12)),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              const SizedBox(height: 32),
              ElevatedButton(onPressed: _submit, style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 56)), child: Text(context.translate('send_join_req'))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(title, style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)));
  }

  Widget _buildImagePickerItem(String key, String label) {
    return InkWell(
      onTap: () => _pickImage(key),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: Colors.grey[300]!), borderRadius: BorderRadius.circular(12), color: _images[key] != null ? Colors.green.withOpacity(0.05) : Colors.grey[50]),
        child: Row(children: [
          Icon(_images[key] != null ? Icons.check_circle : Icons.add_a_photo, color: _images[key] != null ? Colors.green : AppTheme.primaryColor),
          const SizedBox(width: 12), Expanded(child: Text(label, style: GoogleFonts.almarai(fontSize: 14))),
          if (_images[key] != null) ClipRRect(borderRadius: BorderRadius.circular(4), child: Image.file(_images[key]!, width: 40, height: 40, fit: BoxFit.cover)),
        ]),
      ),
    );
  }
}

class PlateLetterFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    String text = newValue.text.replaceAll(' ', '');
    if (text.length > 3) text = text.substring(0, 3);

    String formatted = '';
    for (int i = 0; i < text.length; i++) {
      formatted += text[i];
      if (i != text.length - 1) formatted += ' ';
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
