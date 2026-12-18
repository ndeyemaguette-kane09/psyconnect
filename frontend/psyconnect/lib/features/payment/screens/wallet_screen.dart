import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_ui.dart';
import '../models/payment_models.dart';
import '../models/wallet_models.dart';
import '../services/wallet_service.dart';
import '../widgets/balance_card.dart';
import 'card_registration_screen.dart';
import 'wallet_transactions_screen.dart';

const String _waveLogoAsset = 'assets/images/wave.png';
const String _orangeMoneyLogoAsset = 'assets/images/orange_money.png';

const Color _waveBlue = Color(0xFF1DC8F2);
const Color _orangeOrange = Color(0xFFFF7900);

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key, required this.patientId});

  final int patientId;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _walletService = WalletService();

  bool _loading = true;
  String? _error;
  Wallet? _wallet;
  List<WalletTransaction> _transactions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final wallet = await _walletService.getWallet(widget.patientId);
      List<WalletTransaction> transactions = [];
      try {
        transactions = await _walletService.getTransactions(widget.patientId);
        transactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _wallet = wallet;
        _transactions = transactions;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Solde indisponible.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openDeposit() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _WalletAmountSheet(
        title: 'Recharger mon solde',
        subtitle: 'Choisissez un montant et un opérateur.',
        actionLabel: 'Recharger',
        onSubmit: (amount, method) async {
          await _walletService.deposit(
            widget.patientId,
            WalletAmountRequest(amount: amount, method: method),
          );
        },
      ),
    );
    if (result == true) await _load();
  }

  Future<void> _openWithdraw() async {
    final balance = _wallet?.balance ?? 0;
    if (balance <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Votre solde PsyConnect est vide.')),
      );
      return;
    }
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _WalletAmountSheet(
        title: 'Retirer mon solde',
        subtitle: 'Vers le compte de votre choix.',
        actionLabel: 'Retirer',
        maxAmount: balance,
        onSubmit: (amount, method) async {
          await _walletService.withdraw(
            widget.patientId,
            WalletAmountRequest(amount: amount, method: method),
          );
        },
      ),
    );
    if (result == true) await _load();
  }

  void _openHistory() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WalletTransactionsScreen(patientId: widget.patientId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recent = _transactions.take(4).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.teal,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
          children: [
            BalanceCard(
              label: 'Solde disponible',
              amount: formatAmount(_wallet?.balance ?? 0),
              loading: _loading && _wallet == null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              AppNoticeCard(
                icon: Icons.error_outline,
                title: 'Solde indisponible',
                message: _error,
                accent: AppColors.danger,
              ),
            ],
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: _WalletAction(
                    icon: Icons.add,
                    label: 'Recharger',
                    primary: true,
                    onTap: _loading ? null : _openDeposit,
                  ),
                ),
                Expanded(
                  child: _WalletAction(
                    icon: Icons.arrow_upward,
                    label: 'Retirer',
                    onTap: _loading ? null : _openWithdraw,
                  ),
                ),
                Expanded(
                  child: _WalletAction(
                    icon: Icons.history,
                    label: 'Historique',
                    onTap: _openHistory,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
            SectionHeader(
              title: 'Derniers mouvements',
              actionLabel: _transactions.isEmpty ? null : 'Tout voir',
              onAction: _transactions.isEmpty ? null : _openHistory,
            ),
            const SizedBox(height: 10),
            if (recent.isEmpty && !_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Aucun mouvement pour l\'instant. Rechargez votre solde '
                  'pour payer vos séances.',
                  style: TextStyle(fontSize: 15, color: AppColors.muted),
                ),
              )
            else if (recent.isNotEmpty)
              AppCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(
                  children: [
                    for (final t in recent) WalletTransactionRow(transaction: t),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WalletAction extends StatelessWidget {
  const _WalletAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: primary ? AppColors.text : AppColors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(
                icon,
                color: primary ? Colors.white : AppColors.text,
                size: 24,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: primary ? FontWeight.w800 : FontWeight.w700,
                color: AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _shortMonths = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

PaymentMethod? paymentMethodFromLabel(String? value) {
  final v = value?.toLowerCase() ?? '';
  if (v.contains('wave')) return PaymentMethod.wave;
  if (v.contains('orange')) return PaymentMethod.orangeMoney;
  if (v.contains('carte') || v.contains('card')) return PaymentMethod.card;
  return null;
}

class WalletTransactionRow extends StatelessWidget {
  const WalletTransactionRow({super.key, required this.transaction});

  final WalletTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final credit = transaction.type.isCredit;
    final method = paymentMethodFromLabel(transaction.method);
    final d = transaction.createdAt;
    final date = '${d.day} ${_shortMonths[d.month - 1]} à '
        '${d.hour} h ${d.minute.toString().padLeft(2, '0')}';
    final title = method != null &&
            (transaction.type == WalletTransactionType.deposit ||
                transaction.type == WalletTransactionType.withdrawal)
        ? '${transaction.type.label} ${method.label}'
        : transaction.type.label;

    final Widget leading;
    if (method != null) {
      leading = BrandMark(method: method, size: 44);
    } else {
      final refund = transaction.type == WalletTransactionType.credit;
      leading = SizedBox(
        width: 44,
        height: 44,
        child: Icon(
          refund ? Icons.undo_rounded : Icons.event_outlined,
          size: 21,
          color: refund ? AppColors.teal : AppColors.text,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                Text(
                  date,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(fontSize: 13.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${credit ? '+' : '−'} ${formatAmount(transaction.amount)} F',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: credit ? AppColors.teal : AppColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

// Marques des opérateurs

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.method, this.size = 44});

  final PaymentMethod method;
  final double size;

  String? get _logoAsset {
    switch (method) {
      case PaymentMethod.wave:
        return _waveLogoAsset;
      case PaymentMethod.orangeMoney:
        return _orangeMoneyLogoAsset;
      case PaymentMethod.card:
      case PaymentMethod.wallet:
        return null;
    }
  }

  Color get _color {
    switch (method) {
      case PaymentMethod.wave:
        return _waveBlue;
      case PaymentMethod.orangeMoney:
        return _orangeOrange;
      case PaymentMethod.card:
        return AppColors.tealDark;
      case PaymentMethod.wallet:
        return AppColors.teal;
    }
  }

  String get _initials {
    switch (method) {
      case PaymentMethod.wave:
        return 'W';
      case PaymentMethod.orangeMoney:
        return 'OM';
      case PaymentMethod.card:
        return 'CB';
      case PaymentMethod.wallet:
        return 'PC';
    }
  }

  Widget _fallback() {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _color,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        _initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * (_initials.length > 1 ? 0.32 : 0.42),
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asset = _logoAsset;
    if (asset == null) return _fallback();

    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Image.asset(
        asset,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _fallback(),
      ),
    );
  }
}

// Feuille de recharge / retrait

class _WalletAmountSheet extends StatefulWidget {
  const _WalletAmountSheet({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onSubmit,
    this.maxAmount,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final double? maxAmount;
  final Future<void> Function(double amount, PaymentMethod method) onSubmit;

  @override
  State<_WalletAmountSheet> createState() => _WalletAmountSheetState();
}

class _WalletAmountSheetState extends State<_WalletAmountSheet> {
  final _amountController = TextEditingController();
  PaymentMethod _method = PaymentMethod.wave;
  bool _submitting = false;
  String? _error;
  SavedCard? _card;

  static const _channels = [
    PaymentMethod.wave,
    PaymentMethod.orangeMoney,
    PaymentMethod.card,
  ];

  static const _presets = [2000, 5000, 10000, 25000];

  bool get _isDeposit => widget.maxAmount == null;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(() => setState(() {}));
    SavedCardStore.read().then((card) {
      if (!mounted) return;
      setState(() {
        _card = card;
        if (card != null) _method = PaymentMethod.card;
      });
    });
  }

  Future<void> _addCard() async {
    final card = await Navigator.of(context).push<SavedCard>(
      MaterialPageRoute(builder: (_) => const CardRegistrationScreen()),
    );
    if (card != null && mounted) {
      setState(() {
        _card = card;
        _error = null;
      });
    }
  }

  Future<void> _removeCard() async {
    await SavedCardStore.clear();
    if (mounted) setState(() => _card = null);
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  double? get _amount =>
      double.tryParse(_amountController.text.replaceAll(',', '.'));

  Future<void> _submit() async {
    final amount = _amount;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Saisissez un montant valide.');
      return;
    }
    if (widget.maxAmount != null && amount > widget.maxAmount!) {
      setState(() => _error = 'Le montant dépasse votre solde disponible.');
      return;
    }
    if (_method == PaymentMethod.card && _card == null) {
      setState(() => _error = 'Ajoutez d\'abord une carte.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(amount, _method);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() {
        _error = e is ApiException ? e.message : 'L\'opération a échoué.';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = _amount;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(widget.subtitle, style: theme.textTheme.bodySmall),

              const SizedBox(height: 20),

              // Montant
              TextField(
                controller: _amountController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
                decoration: const InputDecoration(
                  labelText: 'Montant',
                  hintText: '0',
                  suffixText: 'F CFA',
                ),
              ),

              if (_isDeposit) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final preset in _presets) ...[
                      Expanded(
                        child: _PresetChip(
                          amount: preset,
                          selected: amount != null && amount == preset,
                          onTap: _submitting
                              ? null
                              : () => setState(() =>
                                  _amountController.text = preset.toString()),
                        ),
                      ),
                      if (preset != _presets.last) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  'Disponible : ${formatAmount(widget.maxAmount ?? 0)} F CFA',
                  style: theme.textTheme.bodySmall,
                ),
              ],

              const SizedBox(height: 22),

              // Opérateur
              Text(
                _isDeposit ? 'Payer avec' : 'Recevoir sur',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 10),
              for (final channel in _channels) ...[
                _MethodOption(
                  method: channel,
                  selected: _method == channel,
                  onTap: _submitting
                      ? null
                      : () => setState(() => _method = channel),
                ),
                if (channel == PaymentMethod.card &&
                    _method == PaymentMethod.card) ...[
                  const SizedBox(height: 8),
                  _SavedCardRow(
                    card: _card,
                    onAdd: _submitting ? null : _addCard,
                    onRemove: _submitting ? null : _removeCard,
                  ),
                ],
                if (channel != _channels.last) const SizedBox(height: 10),
              ],

              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.lock_outline,
                      size: 14, color: AppColors.muted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Opérateur simulé : aucun montant n\'est réellement '
                      'débité ni versé.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),

              if (_error != null) ...[
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppColors.danger, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                              color: AppColors.danger, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 22),
              ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Colors.white),
                      )
                    : Text(
                        amount != null && amount > 0
                            ? '${widget.actionLabel} ${formatAmount(amount)} F CFA'
                            : widget.actionLabel,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.amount,
    required this.selected,
    required this.onTap,
  });

  final int amount;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.teal : AppColors.white,
      borderRadius: AppRadius.smAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadius.smAll,
            border: Border.all(
              color: selected ? AppColors.teal : AppColors.border,
            ),
          ),
          child: Text(
            formatAmount(amount),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MethodOption extends StatelessWidget {
  const _MethodOption({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final PaymentMethod method;
  final bool selected;
  final VoidCallback? onTap;

  String get _subtitle {
    switch (method) {
      case PaymentMethod.wave:
        return 'Paiement mobile, sans frais';
      case PaymentMethod.orangeMoney:
        return 'Paiement mobile, sans frais';
      case PaymentMethod.card:
        return 'Visa ou Mastercard';
      case PaymentMethod.wallet:
        return 'Solde interne';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      borderColor: selected ? AppColors.teal : AppColors.border,
      child: Row(
        children: [
          BrandMark(method: method, size: 42),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  method.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _subtitle,
                  style: const TextStyle(
                      color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? AppColors.teal : Colors.transparent,
              border: Border.all(
                color: selected ? AppColors.teal : AppColors.borderStrong,
                width: 1.6,
              ),
            ),
            child: selected
                ? const Icon(Icons.check, color: Colors.white, size: 14)
                : null,
          ),
        ],
      ),
    );
  }
}

class _SavedCardRow extends StatelessWidget {
  const _SavedCardRow({
    required this.card,
    required this.onAdd,
    required this.onRemove,
  });

  final SavedCard? card;
  final VoidCallback? onAdd;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final saved = card;
    if (saved == null) {
      return OutlinedButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add_card_outlined, size: 18),
        label: const Text('Ajouter une carte'),
      );
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: 10),
      color: AppColors.tealSoft,
      child: Row(
        children: [
          const Icon(Icons.credit_card, color: AppColors.teal, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${saved.masked}  ·  ${saved.expiry}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                color: AppColors.text,
              ),
            ),
          ),
          TextButton(onPressed: onAdd, child: const Text('Changer')),
          IconButton(
            onPressed: onRemove,
            tooltip: 'Retirer la carte',
            icon: const Icon(Icons.delete_outline,
                size: 20, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
