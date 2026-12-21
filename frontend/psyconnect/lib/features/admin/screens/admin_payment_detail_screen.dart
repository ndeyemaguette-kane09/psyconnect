import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';
import '../../patient/models/psychologist_models.dart';
import '../models/admin_models.dart';
import '../services/admin_service.dart';

class AdminPaymentDetailScreen extends StatefulWidget {
  const AdminPaymentDetailScreen({super.key, required this.payment});

  final Payment payment;

  @override
  State<AdminPaymentDetailScreen> createState() =>
      _AdminPaymentDetailScreenState();
}

class _AdminPaymentDetailScreenState extends State<AdminPaymentDetailScreen> {
  final _adminService = AdminService();
  final _reasonController = TextEditingController();

  late Payment _payment;
  SessionAttendance? _attendance;
  String? _patientName;
  PsychologistProfile? _psychologist;
  bool _attendanceLoading = true;
  bool _attendanceError = false;
  bool _busy = false;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _payment = widget.payment;
    _loadAttendance();
    _loadPeople();
  }

  Future<void> _loadPeople() async {
    try {
      final results = await Future.wait([
        _adminService.patientNames(),
        _adminService.listPsychologists(),
      ]);
      if (!mounted) return;
      final names = results[0] as Map<int, String>;
      final psychologists = results[1] as List<PsychologistProfile>;
      setState(() {
        _patientName = names[_payment.patientId];
        for (final p in psychologists) {
          if (p.id == _payment.psychologistId) _psychologist = p;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadAttendance() async {
    setState(() {
      _attendanceLoading = true;
      _attendanceError = false;
    });
    try {
      final attendance =
          await _adminService.getAttendance(_payment.appointmentId);
      if (!mounted) return;
      setState(() {
        _attendance = attendance;
        _attendanceLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _attendanceError = true;
        _attendanceLoading = false;
      });
    }
  }

  Future<void> _refund() async {
    final reason = _reasonController.text.trim();
    if (reason.length < 5) {
      setState(() => _actionError = 'Indiquez le motif du remboursement.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rembourser le patient ?'),
        content: Text(
          '${_formatXof(_payment.amount)} seront recrédités sur le solde du '
          'patient et retirés des revenus du psychologue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Rembourser'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final updated = await _adminService.refundPayment(_payment.id, reason);
      if (!mounted) return;
      setState(() => _payment = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Le patient a été remboursé.')),
      );
    } catch (e) {
      setState(() => _actionError = 'Remboursement impossible : ${userMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatXof(double amount) {
    final digits = amount.round().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(' ');
      buffer.write(digits[i]);
    }
    return '$buffer FCFA';
  }

  String _formatDateTime(DateTime d) {
    final local = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} à '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _joinedLabel(DateTime? joinedAt) =>
      joinedAt == null ? 'Jamais connecté' : _formatDateTime(joinedAt);

  @override
  Widget build(BuildContext context) {
    final canRefund = _payment.status == PaymentStatus.completed;

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _formatXof(_payment.amount),
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _payment.status.label,
              style: const TextStyle(fontSize: 15, color: AppColors.muted),
            ),
          ),
          const SizedBox(height: 16),
          _InfoRow('Patient', _patientName ?? 'n° ${_payment.patientId ?? '-'}'),
          _InfoRow('Psychologue',
              _psychologist?.fullName ?? 'n° ${_payment.psychologistId ?? '-'}'),
          if (_psychologist?.phoneNumber != null)
            _InfoRow('Tél. psychologue', _psychologist!.phoneNumber!),
          _InfoRow('Rendez-vous', 'n° ${_payment.appointmentId}'),
          if (_payment.appointmentStartTime != null)
            _InfoRow('Séance', _formatDateTime(_payment.appointmentStartTime!)),
          _InfoRow('Payé le', _formatDateTime(_payment.createdAt)),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text(
              'Connexion à la consultation',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
          ),
          if (_attendanceLoading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_attendanceError)
            AppNoticeCard(
              icon: Icons.refresh,
              title: 'Connexions indisponibles',
              message: 'Touchez pour réessayer.',
              accent: AppColors.info,
              onTap: _loadAttendance,
            )
          else ...[
            _InfoRow('Patient', _joinedLabel(_attendance?.patientJoinedAt)),
            _InfoRow('Psychologue',
                _joinedLabel(_attendance?.psychologistJoinedAt)),
          ],
          if (_payment.status == PaymentStatus.refunded) ...[
            const SizedBox(height: 20),
            AppNoticeCard(
              icon: Icons.undo_rounded,
              title: _payment.refundedAt != null
                  ? 'Remboursé le ${_formatDateTime(_payment.refundedAt!)}'
                  : 'Remboursé',
              message: _payment.refundReason ??
                  (_payment.refundedByAdmin
                      ? null
                      : 'Remboursement automatique.'),
              accent: AppColors.info,
            ),
          ],
          if (canRefund) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 24, 4, 10),
              child: Text(
                'Motif du remboursement',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
            ),
            TextField(
              controller: _reasonController,
              maxLines: 3,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              decoration: const InputDecoration(
                hintText: 'Exemple : le psychologue n\'a pas rejoint la séance',
              ),
            ),
          ],
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                _actionError!,
                style: const TextStyle(color: AppColors.danger, fontSize: 14),
              ),
            ),
        ],
      ),
      bottomNavigationBar: canRefund
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    20, 10, 20, 14 + MediaQuery.of(context).viewInsets.bottom),
                child: _busy
                    ? const SizedBox(
                        height: 48,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : FilledButton(
                        onPressed: _refund,
                        child: const Text('Rembourser le patient'),
                      ),
              ),
            )
          : null,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontSize: 16, color: AppColors.muted),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
            ),
          ],
        ),
      );
}
