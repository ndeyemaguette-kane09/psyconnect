import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';
import '../../../core/widgets/auto_refresh.dart';
import '../../auth/models/profile_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/services/profile_service.dart';
import '../../patient/models/appointment_models.dart';
import '../../patient/models/psychologist_models.dart';
import '../../patient/screens/announcements_screen.dart';
import '../../patient/screens/notifications_screen.dart';
import '../../patient/services/appointment_service.dart';
import '../../patient/services/notification_service.dart';
import '../../patient/services/psychologist_service.dart';
import '../utils/patient_name.dart';

class PsychologistHomeTab extends StatefulWidget {
  const PsychologistHomeTab({super.key, this.onOpenAgenda});

  final VoidCallback? onOpenAgenda;

  @override
  State<PsychologistHomeTab> createState() => _PsychologistHomeTabState();
}

class _PsychologistHomeTabState extends State<PsychologistHomeTab>
    with AutoRefresh<PsychologistHomeTab> {
  final _appointmentService = AppointmentService();
  final _psychologistService = PsychologistService();
  final _profileService = ProfileService();
  final _notificationService = NotificationService();

  final _api = ApiClient();
  final _storage = const FlutterSecureStorage();

  bool _loading = true;
  String? _error;
  PsychologistProfile? _me;
  List<Appointment> _appointments = [];
  Map<int, PatientProfile> _patientsById = {};
  int _unreadNotifCount = 0;
  int _newBroadcastCount = 0;

  bool _savingEmergency = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final psychologistId = context.read<AuthProvider>().session?.profileId;
    if (psychologistId == null) {
      setState(() {
        _error = 'Profil psychologue introuvable.';
        _loading = false;
      });
      return;
    }

    try {
      final results = await Future.wait([
        _psychologistService.getPsychologistById(psychologistId),
        _appointmentService.getAppointmentsByPsychologistId(psychologistId),
      ]);
      final me = results[0] as PsychologistProfile;
      final appointments = results[1] as List<Appointment>;
      appointments.sort((a, b) => a.startTime.compareTo(b.startTime));

      final patientIds = appointments.map((a) => a.patientId).toSet();
      final patients =
          await Future.wait(patientIds.map(_safeGetPatientProfile));

      if (!mounted) return;
      setState(() {
        _error = null;
        _me = me;
        _appointments = appointments;
        _patientsById = {
          for (final p in patients)
            if (p != null) p.id: p,
        };
        _loading = false;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _error = 'Impossible de charger le tableau de bord.';
        _loading = false;
      });
    }

    unawaited(_refreshUnreadNotifCount());
    unawaited(_refreshBroadcastBadge());
  }

  Future<void> _refreshUnreadNotifCount() async {
    final psychologistId = context.read<AuthProvider>().session?.profileId;
    if (psychologistId == null) return;
    try {
      final notifications =
          await _notificationService.getNotificationsByUserId(psychologistId);
      final unread = notifications.where((n) => !n.isRead).length;
      if (mounted) setState(() => _unreadNotifCount = unread);
    } catch (_) {
    }
  }

  Future<void> _openNotifications(int psychologistId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(userId: psychologistId),
      ),
    );
    if (mounted) _refreshUnreadNotifCount();
  }

  Future<void> _refreshBroadcastBadge() async {
    try {
      final json = await _api.get(ApiConstants.broadcasts);
      final broadcasts = (json as List).cast<Map<String, dynamic>>();

      final lastSeenStr = await _storage.read(key: 'psy_broadcasts_last_seen');
      final lastSeen = lastSeenStr != null
          ? DateTime.tryParse(lastSeenStr) ?? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0);

      final newCount = broadcasts.where((b) {
        final raw = b['sentAt'] as String?;
        if (raw == null) return false;
        final sentAt = DateTime.tryParse(raw);
        return sentAt != null && sentAt.isAfter(lastSeen);
      }).length;

      if (mounted) setState(() => _newBroadcastCount = newCount);
    } catch (_) {}
  }

  Future<void> _openAnnouncements() async {
    final lastSeenStr = await _storage.read(key: 'psy_broadcasts_last_seen');
    final lastSeen =
        lastSeenStr == null ? null : DateTime.tryParse(lastSeenStr);

    if (!mounted) return;
    setState(() => _newBroadcastCount = 0);

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnnouncementsScreen(lastSeen: lastSeen),
      ),
    );

    await _storage.write(
      key: 'psy_broadcasts_last_seen',
      value: DateTime.now().toIso8601String(),
    );
    if (mounted) _refreshBroadcastBadge();
  }

  Appointment? get _nextAppointment {
    final now = DateTime.now();
    final upcoming = _activeAppointments
        .where((a) => a.startTime.isAfter(now))
        .toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  Future<PatientProfile?> _safeGetPatientProfile(int patientId) async {
    try {
      return await _profileService.getPatientProfileById(patientId);
    } catch (_) {
      return null;
    }
  }

  List<Appointment> get _activeAppointments => _appointments
      .where((a) =>
          a.status != AppointmentStatus.cancelled &&
          a.status != AppointmentStatus.rejected)
      .toList();

  List<Appointment> get _todayAppointments {
    final now = DateTime.now();
    return _activeAppointments
        .where((a) =>
            a.startTime.year == now.year &&
            a.startTime.month == now.month &&
            a.startTime.day == now.day)
        .toList();
  }

  int get _thisWeekCount {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    final nextMonday = monday.add(const Duration(days: 7));
    return _activeAppointments
        .where((a) =>
            !a.startTime.isBefore(monday) && a.startTime.isBefore(nextMonday))
        .length;
  }

  int get _activePatientsCount =>
      _activeAppointments.map((a) => a.patientId).toSet().length;

  Future<void> _updateStatus(Appointment a, AppointmentStatus status) async {
    try {
      await _appointmentService.updateAppointmentStatus(a.id, status);
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Action impossible. Réessayez.')),
      );
    }
  }

  Future<void> _toggleEmergency() async {
    final me = _me;
    if (me == null || _savingEmergency) return;

    final newAvailable = !me.availableForEmergency;
    setState(() => _savingEmergency = true);

    try {
      final updated = await _psychologistService.toggleEmergencyAvailability(
        me.id,
        available: newAvailable,
        freeSession: newAvailable ? me.offersFreeSessions : false,
      );
      if (!mounted) return;
      setState(() {
        _me = updated;
        _savingEmergency = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newAvailable
                ? 'Mode urgence activé — vous apparaissez dans la liste '
                    'd\'aide immédiate.'
                : 'Mode urgence désactivé.',
          ),
          backgroundColor: newAvailable
              ? AppColors.emergency
              : AppColors.muted,
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingEmergency = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e is ApiException
              ? e.message
              : 'Impossible de mettre à jour le mode urgence.'),
          backgroundColor: AppColors.rose,
        ),
      );
    }
  }

  List<Appointment> get _pendingRequests {
    final now = DateTime.now();
    return _appointments
        .where((a) =>
            a.status == AppointmentStatus.pending && a.startTime.isAfter(now))
        .toList();
  }

  String _patientName(int patientId) {
    return patientDisplayName(_patientsById[patientId]);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AuthProvider>().session;
    final fullName = _me == null
        ? ''
        : '${_me!.firstName} ${_me!.lastName}'.trim();
    final displayName =
        fullName.isNotEmpty ? fullName : (session?.pseudo ?? '');
    final profileId = session?.profileId;
    final next = _nextAppointment;
    final pending = _pendingRequests;
    final today = _todayAppointments
        .where((a) => a.status != AppointmentStatus.pending)
        .toList();

    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.teal,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _PsyHero(
            name: displayName,
            broadcastCount: _newBroadcastCount,
            notifCount: _unreadNotifCount,
            onOpenAnnouncements: _openAnnouncements,
            onOpenNotifications:
                profileId == null ? null : () => _openNotifications(profileId),
          ),
          if (_me != null && !_me!.profileVerified)
            _ApprovalStatusBanner(rejected: _me!.rejected),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EmergencyRow(
                  isAvailable: _me?.availableForEmergency ?? false,
                  offersFreeSessions: _me?.offersFreeSessions ?? false,
                  isSaving: _savingEmergency,
                  onToggle: (_me != null && _me!.profileVerified)
                      ? _toggleEmergency
                      : null,
                ),
                const SizedBox(height: 14),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  AppErrorState(
                    title: 'Accueil indisponible',
                    message: _error!,
                    onRetry: _load,
                  )
                else ...[
                  if (next != null) ...[
                    const SectionHeader(
                      title: 'Prochaine consultation',
                      padding: EdgeInsets.symmetric(horizontal: 4),
                    ),
                    const SizedBox(height: 10),
                    _NextConsultationPanel(
                      appointment: next,
                      patientName: _patientName(next.patientId),
                      onOpen: widget.onOpenAgenda,
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (pending.isNotEmpty) ...[
                    const SectionHeader(
                      title: 'À traiter',
                      padding: EdgeInsets.symmetric(horizontal: 4),
                    ),
                    const SizedBox(height: 10),
                    for (final a in pending)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RequestCard(
                          appointment: a,
                          patientName: _patientName(a.patientId),
                          onConfirm: () =>
                              _updateStatus(a, AppointmentStatus.confirmed),
                          onReject: () =>
                              _updateStatus(a, AppointmentStatus.rejected),
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
                  const SectionHeader(
                    title: 'Aujourd\'hui',
                    padding: EdgeInsets.symmetric(horizontal: 4),
                  ),
                  const SizedBox(height: 10),
                  if (today.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'Journée libre.',
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.5,
                          color: AppColors.muted,
                        ),
                      ),
                    )
                  else
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Column(
                        children: [
                          for (final a in today)
                            _TodayRow(
                              appointment: a,
                              patientName: _patientName(a.patientId),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 26),
                  const SectionHeader(
                    title: 'Cette semaine',
                    padding: EdgeInsets.symmetric(horizontal: 4),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.6,
                          color: AppColors.textSecondary,
                        ),
                        children: [
                          TextSpan(
                            text: _thisWeekCount <= 1
                                ? '$_thisWeekCount consultation'
                                : '$_thisWeekCount consultations',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                          TextSpan(
                            text: _thisWeekCount <= 1
                                ? ' prévue cette semaine, '
                                : ' prévues cette semaine, ',
                          ),
                          TextSpan(
                            text: _activePatientsCount <= 1
                                ? '$_activePatientsCount patient'
                                : '$_activePatientsCount patients',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                          TextSpan(
                            text: _me?.rating != null && _me!.rating! > 0
                                ? '${_activePatientsCount <= 1 ? ' suivi' : ' suivis'}, note moyenne de '
                                    '${_me!.rating!.toStringAsFixed(1).replaceAll('.', ',')}.'
                                : '${_activePatientsCount <= 1 ? ' suivi' : ' suivis'}, pas encore d\'avis reçu.',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _weekdays = [
  'Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche',
];

String _hour(DateTime d) => d.minute == 0
    ? '${d.hour} h'
    : '${d.hour} h ${d.minute.toString().padLeft(2, '0')}';

class _PsyHero extends StatelessWidget {
  const _PsyHero({
    required this.name,
    required this.broadcastCount,
    required this.notifCount,
    required this.onOpenAnnouncements,
    required this.onOpenNotifications,
  });

  final String name;
  final int broadcastCount;
  final int notifCount;
  final VoidCallback onOpenAnnouncements;
  final VoidCallback? onOpenNotifications;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
        child: Row(
          children: [
            AppAvatar(name: name, size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                  const Text(
                    'Psychologue',
                    style: TextStyle(fontSize: 14, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            _PsyHeroButton(
              icon: Icons.campaign_outlined,
              tooltip: 'Annonces',
              badge: broadcastCount,
              onTap: onOpenAnnouncements,
            ),
            _PsyHeroButton(
              icon: Icons.notifications_none_rounded,
              tooltip: 'Notifications',
              badge: notifCount,
              onTap: onOpenNotifications,
            ),
          ],
        ),
      ),
    );
  }
}

class _PsyHeroButton extends StatelessWidget {
  const _PsyHeroButton({
    required this.icon,
    required this.tooltip,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final int badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              child: Icon(
                icon,
                size: 23,
                color: onTap == null ? AppColors.faint : AppColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmergencyRow extends StatelessWidget {
  const _EmergencyRow({
    required this.isAvailable,
    required this.offersFreeSessions,
    required this.isSaving,
    required this.onToggle,
  });

  final bool isAvailable;
  final bool offersFreeSessions;
  final bool isSaving;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final active = isAvailable;
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: isSaving ? null : onToggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Urgences',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                        if (active) ...[
                          const SizedBox(width: 8),
                          const Text(
                            'Actif',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.alert,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSaving
                          ? 'Mise à jour…'
                          : active
                              ? (offersFreeSessions
                                  ? 'Visible dans l\'aide immédiate, séance gratuite'
                                  : 'Vous apparaissez dans l\'aide immédiate')
                              : 'Pour apparaître dans l\'aide immédiate',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: active,
                activeTrackColor: AppColors.alert,
                onChanged: (onToggle == null || isSaving)
                    ? null
                    : (_) => onToggle!(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApprovalStatusBanner extends StatelessWidget {
  const _ApprovalStatusBanner({required this.rejected});

  final bool rejected;

  static const _adminEmail = 'admin@psyconnect.sn';
  static const _adminPhone = '+221 77 125 36 82';

  @override
  Widget build(BuildContext context) {
    final ink = rejected ? Colors.white : AppColors.text;
    return Container(
      width: double.infinity,
      color: rejected ? AppColors.alert : AppColors.gold,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            rejected ? Icons.block_rounded : Icons.hourglass_top_rounded,
            color: ink,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rejected ? 'Profil refusé' : 'Profil en cours de validation',
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 16.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  rejected
                      ? 'Une erreur ? Écrivez à l\'équipe PsyConnect :'
                      : 'Les patients ne vous voient pas encore. L\'équipe '
                          'vérifie votre diplôme et votre licence.',
                  style: TextStyle(color: ink, fontSize: 14.5, height: 1.4),
                ),
                if (rejected) ...[
                  const SizedBox(height: 4),
                  const Text(
                    '$_adminEmail, $_adminPhone',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _monthShort = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

String _modality(ConsultationType type) {
  switch (type) {
    case ConsultationType.video:
      return 'en vidéo';
    case ConsultationType.audio:
      return 'en audio';
    case ConsultationType.chat:
      return 'par écrit';
    case ConsultationType.physical:
      return 'au cabinet';
  }
}

class _NextConsultationPanel extends StatelessWidget {
  const _NextConsultationPanel({
    required this.appointment,
    required this.patientName,
    this.onOpen,
  });

  final Appointment appointment;
  final String patientName;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final start = appointment.startTime;
    final now = DateTime.now();
    final days = DateTime(start.year, start.month, start.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final isToday = days <= 0;
    final title = isToday
        ? "Aujourd'hui, ${_hour(start)}"
        : '${_weekdays[start.weekday - 1]} ${start.day} '
            '${_monthShort[start.month - 1]}, ${_hour(start)}';
    final isCall = appointment.consultationType == ConsultationType.video ||
        appointment.consultationType == ConsultationType.audio;
    final callOpen = isToday &&
        isCall &&
        appointment.status == AppointmentStatus.confirmed &&
        now.isAfter(start.subtract(const Duration(minutes: 10)));
    final status = appointment.status == AppointmentStatus.pending
        ? 'À confirmer'
        : callOpen
            ? 'Appel ouvert'
            : 'Confirmée';
    final statusColor = appointment.status == AppointmentStatus.pending
        ? AppColors.goldDark
        : AppColors.teal;

    return AppCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 58,
            decoration: const BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(25),
                bottom: Radius.circular(8),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 4),
                Text(
                  '${start.day}',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: AppColors.teal,
                    height: 1,
                  ),
                ),
                Text(
                  _monthShort[start.month - 1],
                  style: const TextStyle(fontSize: 12, color: AppColors.teal),
                ),
              ],
            ),
          ),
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
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$patientName, ${_modality(appointment.consultationType)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: AppColors.muted),
                ),
                const SizedBox(height: 3),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (callOpen && onOpen != null)
            Material(
              color: AppColors.teal,
              shape: const StadiumBorder(),
              child: InkWell(
                onTap: onOpen,
                customBorder: const StadiumBorder(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    'Rejoindre',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            )
          else
            const Icon(Icons.chevron_right_rounded,
                color: AppColors.muted, size: 22),
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.appointment,
    required this.patientName,
    required this.onConfirm,
    required this.onReject,
  });

  final Appointment appointment;
  final String patientName;
  final VoidCallback onConfirm;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final start = appointment.startTime;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppAvatar(name: patientName, size: 50),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    Text(
                      'Demande pour ${_weekdays[start.weekday - 1].toLowerCase()} '
                      '${start.day}, à ${_hour(start)}, '
                      '${_modality(appointment.consultationType)}',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onConfirm,
                  child: const Text('Accepter'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: onReject,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.sand,
                    foregroundColor: AppColors.text,
                  ),
                  child: const Text('Refuser'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.appointment, required this.patientName});

  final Appointment appointment;
  final String patientName;

  @override
  Widget build(BuildContext context) {
    final status = appointment.status;
    final solid = status == AppointmentStatus.confirmed
        ? AppColors.teal
        : status == AppointmentStatus.completed
            ? AppColors.muted
            : AppColors.goldDark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              _hour(appointment.startTime),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patientName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                Text(
                  appointment.consultationType.label,
                  style: const TextStyle(fontSize: 14, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Text(
            status.label,
            style: TextStyle(
              color: solid,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
