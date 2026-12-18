import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_ui.dart';

class SavedCard {
  const SavedCard({
    required this.brand,
    required this.last4,
    required this.holder,
    required this.expiry,
  });

  final String brand;
  final String last4;
  final String holder;
  final String expiry;

  String get masked => '$brand •••• $last4';
}

class SavedCardStore {
  SavedCardStore._();

  static const _storage = FlutterSecureStorage();
  static const _keyBrand = 'sim_card_brand';
  static const _keyLast4 = 'sim_card_last4';
  static const _keyHolder = 'sim_card_holder';
  static const _keyExpiry = 'sim_card_expiry';

  static Future<SavedCard?> read() async {
    final last4 = await _storage.read(key: _keyLast4);
    if (last4 == null) return null;
    return SavedCard(
      brand: await _storage.read(key: _keyBrand) ?? 'Carte',
      last4: last4,
      holder: await _storage.read(key: _keyHolder) ?? '',
      expiry: await _storage.read(key: _keyExpiry) ?? '',
    );
  }

  static Future<void> save(SavedCard card) async {
    await Future.wait([
      _storage.write(key: _keyBrand, value: card.brand),
      _storage.write(key: _keyLast4, value: card.last4),
      _storage.write(key: _keyHolder, value: card.holder),
      _storage.write(key: _keyExpiry, value: card.expiry),
    ]);
  }

  static Future<void> clear() async {
    await Future.wait([
      _storage.delete(key: _keyBrand),
      _storage.delete(key: _keyLast4),
      _storage.delete(key: _keyHolder),
      _storage.delete(key: _keyExpiry),
    ]);
  }
}

class CardRegistrationScreen extends StatefulWidget {
  const CardRegistrationScreen({super.key});

  @override
  State<CardRegistrationScreen> createState() => _CardRegistrationScreenState();
}

class _CardRegistrationScreenState extends State<CardRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _numberController = TextEditingController();
  final _holderController = TextEditingController();
  final _expiryController = TextEditingController();
  final _cvcController = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _numberController.addListener(() => setState(() {}));
    _holderController.addListener(() => setState(() {}));
    _expiryController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _numberController.dispose();
    _holderController.dispose();
    _expiryController.dispose();
    _cvcController.dispose();
    super.dispose();
  }

  String get _digits => _numberController.text.replaceAll(RegExp(r'\D'), '');

  String get _brand {
    final d = _digits;
    if (d.startsWith('4')) return 'Visa';
    if (RegExp(r'^(5[1-5]|2[2-7])').hasMatch(d)) return 'Mastercard';
    return 'Carte';
  }

  String? _validateNumber(String? _) {
    final d = _digits;
    if (d.length != 16) return 'Le numéro doit compter 16 chiffres.';
    return null;
  }

  String? _validateExpiry(String? value) {
    final match = RegExp(r'^(\d{2})/(\d{2})$').firstMatch(value ?? '');
    if (match == null) return 'Format MM/AA.';
    final month = int.parse(match.group(1)!);
    final year = 2000 + int.parse(match.group(2)!);
    if (month < 1 || month > 12) return 'Mois invalide.';
    final now = DateTime.now();
    if (DateTime(year, month + 1).isBefore(DateTime(now.year, now.month))) {
      return 'Carte expirée.';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final d = _digits;
    final card = SavedCard(
      brand: _brand,
      last4: d.substring(d.length - 4),
      holder: _holderController.text.trim(),
      expiry: _expiryController.text,
    );
    await SavedCardStore.save(card);
    if (mounted) Navigator.of(context).pop(card);
  }

  @override
  Widget build(BuildContext context) {
    final d = _digits.padRight(16, '•');
    final preview = [
      for (var i = 0; i < 16; i += 4) d.substring(i, i + 4),
    ].join(' ');

    return Scaffold(
      appBar: AppBar(title: const Text('Ajouter une carte')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              const AppNoticeCard(
                icon: Icons.info_outline,
                title: 'Carte de démonstration',
                message: 'L\'enregistrement est simulé.',
              ),
              const SizedBox(height: 20),
              Container(
                height: 180,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.teal,
                  borderRadius: AppRadius.mdAll,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.credit_card,
                            color: AppColors.tealLight, size: 26),
                        const Spacer(),
                        Text(
                          _brand,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      preview,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _holderController.text.isEmpty
                                ? 'NOM DU TITULAIRE'
                                : _holderController.text.toUpperCase(),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: AppColors.tealLight, fontSize: 12.5),
                          ),
                        ),
                        Text(
                          _expiryController.text.isEmpty
                              ? 'MM/AA'
                              : _expiryController.text,
                          style: const TextStyle(
                              color: AppColors.tealLight, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _numberController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(16),
                  _GroupFormatter(),
                ],
                decoration: const InputDecoration(
                  labelText: 'Numéro de carte',
                  hintText: '4242 4242 4242 4242',
                ),
                validator: _validateNumber,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _holderController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Nom du titulaire',
                ),
                validator: (v) => (v == null || v.trim().length < 2)
                    ? 'Indiquez le nom inscrit sur la carte.'
                    : null,
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _expiryController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                        _ExpiryFormatter(),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Expiration',
                        hintText: 'MM/AA',
                      ),
                      validator: _validateExpiry,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _cvcController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'CVC',
                        hintText: '123',
                      ),
                      validator: (v) => (v == null || v.length != 3)
                          ? '3 chiffres.'
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Text('Enregistrer la carte'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(' ', '');
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll('/', '');
    final text = digits.length > 2
        ? '${digits.substring(0, 2)}/${digits.substring(2)}'
        : digits;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
