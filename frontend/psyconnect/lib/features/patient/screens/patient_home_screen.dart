import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';
import '../../../core/widgets/auto_refresh.dart';
import '../../auth/models/profile_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/services/profile_service.dart';
import '../../companion/screens/xalaat_screen.dart';
import '../../journal/models/journal_models.dart';
import '../../journal/screens/journal_screen.dart';
import '../../journal/screens/mood_progress_screen.dart';
import '../../journal/services/journal_service.dart';
import '../../payment/screens/wallet_screen.dart';
import '../../psychologist/models/recommendation_models.dart';
import '../../psychologist/services/recommendation_service.dart';
import '../models/appointment_models.dart';
import '../models/psychologist_models.dart';
import '../services/appointment_service.dart';
import '../services/notification_service.dart';
import '../services/psychologist_service.dart';
import '../widgets/psychologist_card.dart';
import 'announcements_screen.dart';
import 'emergency_screen.dart';
import 'notifications_screen.dart';
import 'psychologist_profile_screen.dart';

class PatientHomeScreen extends StatefulWidget {
  const PatientHomeScreen({
    super.key,
    required this.onOpenSearch,
    required this.onOpenProfile,
    this.onOpenAppointments,
  });

  final VoidCallback onOpenSearch;

  final VoidCallback onOpenProfile;

  final VoidCallback? onOpenAppointments;

  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen>
    with AutoRefresh<PatientHomeScreen> {
  final _psychologistService = PsychologistService();
  final _appointmentService = AppointmentService();
  final _profileService = ProfileService();
  final _journalService = JournalService();
  final _notificationService = NotificationService();
  final _recommendationService = RecommendationService();
  final _api = ApiClient();
  final _storage = const FlutterSecureStorage();

  bool _loading = true;
  List<PsychologistProfile> _recommended = [];
  Appointment? _nextAppointment;
  PsychologistProfile? _nextAppointmentPsychologist;
  PatientProfile? _patientProfile;
  List<JournalEntry> _journal = [];
  int _unreadNotifCount = 0;
  int _newBroadcastCount = 0;
  List<SessionRecommendation> _pendingRecommendations = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load(silent: true);

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);

    final patientId = context.read<AuthProvider>().session?.profileId;

    List<PsychologistProfile> psychologists = [];
    try {
      psychologists = await _psychologistService.getAllPsychologists();
    } catch (_) {}

    List<PsychologistProfile> recommended = [];
    if (patientId != null) {
      try {
        recommended = await _psychologistService.getRecommendations(
          patientId,
          topN: 5,
        );
      } catch (_) {}
    }
    if (recommended.isEmpty) {
      recommended = ([...psychologists]
            ..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0)))
          .take(5)
          .toList();
    }

    PatientProfile? patientProfile;
    if (patientId != null) {
      try {
        patientProfile = await _profileService.getPatientProfileById(patientId);
      } catch (_) {}
    }

    List<JournalEntry> journal = [];
    try {
      journal = await _journalService.getMyEntries();
    } catch (_) {}

    Appointment? next;
    PsychologistProfile? nextPsy;
    if (patientId != null) {
      try {
        final appointments =
            await _appointmentService.getAppointmentsByPatientId(patientId);
        final now = DateTime.now();
        final upcoming = appointments.where((a) =>
            a.startTime.isAfter(now) &&
            (a.status == AppointmentStatus.pending ||
                a.status == AppointmentStatus.confirmed)).toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
        if (upcoming.isNotEmpty) {
          next = upcoming.first;
          nextPsy = psychologists
              .where((p) => p.id == next!.psychologistId)
              .cast<PsychologistProfile?>()
              .firstWhere((_) => true, orElse: () => null);
        }
      } catch (_) {}
    }

    List<SessionRecommendation> pendingRecos = [];
    try {
      pendingRecos = await _recommendationService.getMyPendingRecommendations();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _recommended = recommended;
      _nextAppointment = next;
      _nextAppointmentPsychologist = nextPsy;
      _patientProfile = patientProfile;
      _journal = journal;
      _pendingRecommendations = pendingRecos;
      _loading = false;
    });

    _refreshUnreadNotifCount();
    _refreshBroadcastBadge();
  }

  Future<void> _refreshUnreadNotifCount() async {
    final patientId = context.read<AuthProvider>().session?.profileId;
    if (patientId == null) return;
    try {
      final notifs =
          await _notificationService.getNotificationsByUserId(patientId);
      final unread = notifs.where((n) => !n.isRead).length;
      if (mounted) setState(() => _unreadNotifCount = unread);
    } catch (_) {}
  }

  Future<void> _openNotifications(int patientId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(userId: patientId),
      ),
    );
    if (mounted) _refreshUnreadNotifCount();
  }

  Future<void> _refreshBroadcastBadge() async {
    try {
      final json = await _api.get(ApiConstants.broadcasts);
      final broadcasts = (json as List).cast<Map<String, dynamic>>();

      final lastSeenStr =
          await _storage.read(key: 'patient_broadcasts_last_seen');
      final lastSeen = lastSeenStr != null
          ? DateTime.tryParse(lastSeenStr) ??
              DateTime.fromMillisecondsSinceEpoch(0)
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
    final lastSeenStr =
        await _storage.read(key: 'patient_broadcasts_last_seen');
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
      key: 'patient_broadcasts_last_seen',
      value: DateTime.now().toIso8601String(),
    );
    if (mounted) _refreshBroadcastBadge();
  }

  Future<void> _openWallet(int patientId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WalletScreen(patientId: patientId)),
    );
    if (mounted) _load();
  }

  List<String> get _missingProfileFields {
    final profile = _patientProfile;
    if (profile == null) return [];
    final missing = <String>[];
    if (profile.preferredLanguage == null ||
        profile.preferredLanguage!.trim().isEmpty) {
      missing.add('langue préférée');
    }
    if (profile.emergencyContactName == null ||
        profile.emergencyContactName!.trim().isEmpty) {
      missing.add("contact d'urgence");
    }
    return missing;
  }

  void _onIncompleteProfileTap() => widget.onOpenProfile();

  Future<void> _markRecommendationDone(SessionRecommendation reco) async {
    try {
      await _recommendationService.markCompleted(reco.id);
      if (!mounted) return;
      setState(
          () => _pendingRecommendations.removeWhere((r) => r.id == reco.id));
    } catch (_) {}
  }

  void _openProfile(int psychologistId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PsychologistProfileScreen(psychologistId: psychologistId),
      ),
    );
  }

  List<double?> get _lastWeekMoods {
    final today = DateTime.now();
    final days = List.generate(7, (i) {
      final d = today.subtract(Duration(days: 6 - i));
      return DateTime(d.year, d.month, d.day);
    });
    return days.map((day) {
      final moods = _journal
          .where((e) =>
              e.moodRating != null &&
              e.createdAt.year == day.year &&
              e.createdAt.month == day.month &&
              e.createdAt.day == day.day)
          .map((e) => e.moodRating!)
          .toList();
      if (moods.isEmpty) return null;
      return moods.reduce((a, b) => a + b) / moods.length;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AuthProvider>().session;
    final profileId = session?.profileId;

    final profile = _patientProfile;
    final fullName = profile == null
        ? ''
        : '${profile.firstName} ${profile.lastName}'.trim();
    final displayName = (profile?.anonymousMode ?? false) || fullName.isEmpty
        ? (session?.pseudo ?? '')
        : fullName;

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            color: AppColors.teal,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _HomeHero(
                  name: displayName,
                  onOpenProfile: widget.onOpenProfile,
                  broadcastCount: _newBroadcastCount,
                  notifCount: _unreadNotifCount,
                  onOpenAnnouncements: _openAnnouncements,
                  onOpenNotifications: profileId == null
                      ? null
                      : () => _openNotifications(profileId),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else ...[
                        if (_nextAppointment != null) ...[
                          const SectionHeader(title: 'Prochaine séance'),
                          const SizedBox(height: 10),
                          _NextAppointmentRow(
                            appointment: _nextAppointment!,
                            psychologist: _nextAppointmentPsychologist,
                            onOpen: widget.onOpenAppointments,
                          ),
                          const SizedBox(height: 14),
                        ],
                        _HomeEntry(
                          icon: Icons.chat_bubble_outline_rounded,
                          iconColor: AppColors.goldDark,
                          title: 'Parler à Xalaat',
                          subtitle: 'Confidentiel, à toute heure',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const XalaatScreen()),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (_missingProfileFields.isNotEmpty) ...[
                          _ProfileReminder(
                            missing: _missingProfileFields,
                            onTap: _onIncompleteProfileTap,
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_pendingRecommendations.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SectionHeader(
                            title: 'Avant ma prochaine séance',
                            subtitle:
                                '${_pendingRecommendations.length} conseil(s) à cocher',
                          ),
                          const SizedBox(height: 10),
                          ..._pendingRecommendations.map(
                            (r) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _RecommendationTile(
                                recommendation: r,
                                onDone: () => _markRecommendationDone(r),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        const SizedBox(height: 14),
                        const SectionHeader(title: 'Mon suivi'),
                        const SizedBox(height: 10),
                        AppCard(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 4),
                          child: Column(
                            children: [
                              _HomeRow(
                                icon: Icons.show_chart_rounded,
                                title: 'Mes progrès',
                                subtitle: 'Humeur sur 7 jours',
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MoodSparkline(values: _lastWeekMoods),
                                    const SizedBox(width: 6),
                                    const Icon(Icons.chevron_right_rounded,
                                        color: AppColors.muted, size: 22),
                                  ],
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          const MoodProgressScreen()),
                                ),
                              ),
                              _HomeRow(
                                icon: Icons.book_outlined,
                                title: 'Mon journal',
                                subtitle: 'Noter mon humeur du jour',
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const JournalScreen()),
                                ),
                              ),
                              if (profileId != null)
                                _HomeRow(
                                  icon: Icons.account_balance_wallet_outlined,
                                  title: 'Mon portefeuille',
                                  subtitle: 'Recharger, historique',
                                  onTap: () => _openWallet(profileId),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        SectionHeader(
                          title: 'Recommandé pour vous',
                          actionLabel: 'Voir tout',
                          onAction: widget.onOpenSearch,
                        ),
                        const SizedBox(height: 10),
                        if (_recommended.isEmpty)
                          AppEmptyState(
                            icon: Icons.person_search_outlined,
                            title: 'Aucun psychologue disponible',
                            message:
                                'Revenez dans un moment, ou lancez une recherche '
                                'manuelle.',
                            actionLabel: 'Chercher',
                            onAction: widget.onOpenSearch,
                          )
                        else
                          AppCard(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 4),
                            child: Column(
                              children: [
                                for (final p in _recommended)
                                  PsychologistMiniCard(
                                    psychologist: p,
                                    onTap: () => _openProfile(p.id),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          child: _SosButton(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const EmergencyScreen()),
            ),
          ),
        ),
      ],
    );
  }
}

const _weekdays = [
  'Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche',
];

const _monthShort = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

class _HomeHero extends StatelessWidget {
  const _HomeHero({
    required this.name,
    required this.onOpenProfile,
    required this.broadcastCount,
    required this.notifCount,
    required this.onOpenAnnouncements,
    required this.onOpenNotifications,
  });

  final String name;
  final VoidCallback onOpenProfile;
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
            Expanded(
              child: InkWell(
                onTap: onOpenProfile,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      AppAvatar(name: name, size: 44),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _HeroIconButton(
              icon: Icons.campaign_outlined,
              tooltip: 'Annonces',
              badge: broadcastCount,
              onTap: onOpenAnnouncements,
            ),
            _HeroIconButton(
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

class _HeroIconButton extends StatelessWidget {
  const _HeroIconButton({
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

class _HomeEntry extends StatelessWidget {
  const _HomeEntry({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 14.5,
                    height: 1.35,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              color: AppColors.muted, size: 22),
        ],
      ),
    );
  }
}

class _HomeRow extends StatelessWidget {
  const _HomeRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: AppColors.teal, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.muted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            trailing ??
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.muted, size: 22),
          ],
        ),
      ),
    );
  }
}

class _SosButton extends StatelessWidget {
  const _SosButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.phone_outlined, color: AppColors.danger, size: 24),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "J'ai besoin d'aide maintenant",
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        height: 1.25,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Un psychologue disponible tout de suite',
                      style: TextStyle(color: AppColors.muted, fontSize: 14),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: AppColors.danger, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecommendationTile extends StatelessWidget {
  const _RecommendationTile({
    required this.recommendation,
    required this.onDone,
  });

  final SessionRecommendation recommendation;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onDone,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.radio_button_unchecked,
                color: AppColors.teal, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recommendation.content,
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
                const SizedBox(height: 6),
                const AppPill(
                  label: 'Conseil de votre psychologue',
                  icon: Icons.psychology_outlined,
                  dense: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _modalityPhrase(ConsultationType type) {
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

class _NextAppointmentRow extends StatelessWidget {
  const _NextAppointmentRow({
    required this.appointment,
    this.psychologist,
    this.onOpen,
  });

  final Appointment appointment;
  final PsychologistProfile? psychologist;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final start = appointment.startTime;
    final now = DateTime.now();
    final time = start.minute == 0
        ? '${start.hour} h'
        : '${start.hour} h ${start.minute.toString().padLeft(2, '0')}';
    final daysAway = DateTime(start.year, start.month, start.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final isToday = daysAway <= 0;
    final title = isToday
        ? "Aujourd'hui, $time"
        : '${_weekdays[start.weekday - 1]} ${start.day} '
            '${_monthShort[start.month - 1]}, $time';
    final name = psychologist?.fullName ?? 'Votre psychologue';
    final isCall = appointment.consultationType == ConsultationType.video ||
        appointment.consultationType == ConsultationType.audio;
    final callOpen = isToday &&
        isCall &&
        appointment.status == AppointmentStatus.confirmed &&
        now.isAfter(start.subtract(const Duration(minutes: 10)));

    final String status;
    final Color statusColor;
    if (appointment.status == AppointmentStatus.pending) {
      status = 'En attente du psychologue';
      statusColor = AppColors.goldDark;
    } else if (callOpen) {
      status = 'Appel ouvert';
      statusColor = AppColors.teal;
    } else if (isToday) {
      status = 'Confirmée, aujourd’hui';
      statusColor = AppColors.teal;
    } else {
      status = daysAway == 1
          ? 'Confirmée, demain'
          : 'Confirmée, dans $daysAway jours';
      statusColor = AppColors.teal;
    }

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
                  '$name, ${_modalityPhrase(appointment.consultationType)}',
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

class _ProfileReminder extends StatelessWidget {
  const _ProfileReminder({required this.missing, required this.onTap});

  final List<String> missing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Complétez votre profil',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Encore à renseigner : ${missing.join(', ')}.',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.goldDark, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
