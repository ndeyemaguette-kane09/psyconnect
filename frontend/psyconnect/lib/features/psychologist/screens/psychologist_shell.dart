import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/services/profile_service.dart';
import '../../call/models/session_models.dart';
import '../../call/screens/emergency_call_screen.dart';
import '../../call/services/session_service.dart';
import '../../messaging/models/messaging_models.dart';
import '../../messaging/screens/chat_screen.dart';
import '../../messaging/services/messaging_service.dart';
import '../../patient/models/notification_models.dart';
import '../../patient/services/notification_service.dart';
import '../../patient/screens/notifications_screen.dart';
import 'agenda_tab.dart';
import 'patients_tab.dart';
import 'psychologist_home_tab.dart';
import 'psychologist_messages_tab.dart';
import 'psychologist_stats_tab.dart';

// parcours psy : Accueil · Agenda   [FAB Patients]   Messages · Stats
class PsychologistShell extends StatefulWidget {
  const PsychologistShell({super.key});

  @override
  State<PsychologistShell> createState() => _PsychologistShellState();
}

// index 2 = Patients (FAB), index 3 = Messages
const _fabTabIndex = 2;
const _messagesTabIndex = 3;

class _PsychologistShellState extends State<PsychologistShell>
    with WidgetsBindingObserver {
  int _index = 0;
  bool _fabDown = false;
  final _messagingService = MessagingService();
  final _notificationService = NotificationService();
  final _profileService = ProfileService();

  int _unreadCount = 0;
  Timer? _unreadTimer;

  final _sessionService = SessionService();
  final _answeredEmergencyIds = <int>{};
  bool _emergencyDialogOpen = false;

  final _seenNotifIds = <int>{};
  bool _notifInitialLoadDone = false;
  OverlayEntry? _notifPopupEntry;
  final Map<int, DateTime> _seenConversationActivity = {};
  bool _conversationsSeeded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshUnreadCount();
    _unreadTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        _refreshUnreadCount();
        _pollNotifications();
        _pollEmergencyCalls();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pollNotifications();
      _pollEmergencyCalls();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unreadTimer?.cancel();
    _notifPopupEntry?.remove();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshUnreadCount();
      _pollNotifications();
      _pollEmergencyCalls();
    }
  }

  Future<void> _pollEmergencyCalls() async {
    if (_emergencyDialogOpen) return;
    List<CallSession> calls;
    try {
      calls = await _sessionService.getIncomingEmergencySessions();
    } catch (_) {
      return;
    }
    final call = calls
        .where((c) => !_answeredEmergencyIds.contains(c.id))
        .cast<CallSession?>()
        .firstWhere((_) => true, orElse: () => null);
    if (call == null || !mounted) return;

    _answeredEmergencyIds.add(call.id);
    _emergencyDialogOpen = true;
    HapticFeedback.heavyImpact();
    final join = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.phone_in_talk, color: AppColors.emergency),
        title: const Text("Appel d'urgence"),
        content: const Text(
          'Un patient a besoin de vous maintenant. '
          "Il vous attend dans l'appel.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Indisponible'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.emergency,
            ),
            child: const Text('Rejoindre'),
          ),
        ],
      ),
    );
    _emergencyDialogOpen = false;
    if (join != true) {
      try {
        await _sessionService.declineEmergencySession(call.id);
      } catch (_) {}
      return;
    }
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EmergencyCallScreen(
          session: call,
          peerName: 'Un patient',
          forPsychologist: true,
        ),
      ),
    );
  }

  Future<void> _refreshUnreadCount() async {
    try {
      final conversations = await _messagingService.getMyConversations();
      final total = conversations.fold<int>(0, (sum, c) => sum + c.unreadCount);
      if (mounted) setState(() => _unreadCount = total);
      _checkNewMessages(conversations);
    } catch (_) {}
  }

  void _checkNewMessages(List<Conversation> conversations) {
    if (!_conversationsSeeded) {
      for (final c in conversations) {
        _seenConversationActivity[c.id] = c.lastMessageAt;
      }
      _conversationsSeeded = true;
      return;
    }
    Conversation? firstNew;
    for (final c in conversations) {
      final seen = _seenConversationActivity[c.id];
      final isNew = c.unreadCount > 0 &&
          (seen == null || c.lastMessageAt.isAfter(seen));
      _seenConversationActivity[c.id] = c.lastMessageAt;
      firstNew ??= isNew ? c : null;
    }
    if (firstNew != null && mounted) {
      _showMessagePopup(firstNew);
    }
  }

  void _showMessagePopup(Conversation conversation) {
    final synthetic = AppNotification(
      id: -conversation.id,
      userId: 0,
      title: 'Nouveau message',
      message: 'Vous avez reçu un nouveau message.',
      type: AppNotificationType.newMessage,
      createdAt: conversation.lastMessageAt,
      isRead: false,
    );
    _showNotifPopup(
      synthetic,
      0,
      onOpen: () async {
        _dismissNotifPopup();
        String name = 'Patient';
        try {
          final patient = await _profileService
              .getPatientProfileById(conversation.patientId);
          final full = '${patient.firstName} ${patient.lastName}'.trim();
          if (full.isNotEmpty) name = full;
        } catch (_) {}
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChatScreen(
              conversationId: conversation.id,
              otherDisplayName: name,
            ),
          ),
        );
        if (mounted) _refreshUnreadCount();
      },
    );
  }

  Future<void> _pollNotifications() async {
    final profileId = context.read<AuthProvider>().session?.profileId;
    if (profileId == null) return;
    try {
      final notifs =
          await _notificationService.getNotificationsByUserId(profileId);
      if (!_notifInitialLoadDone) {
        _seenNotifIds.addAll(notifs.map((n) => n.id));
        _notifInitialLoadDone = true;
        return;
      }
      final newNotifs =
          notifs.where((n) => !_seenNotifIds.contains(n.id)).toList();
      _seenNotifIds.addAll(notifs.map((n) => n.id));
      if (newNotifs.isNotEmpty && mounted) {
        _showNotifPopup(newNotifs.first, newNotifs.length - 1);
      }
    } catch (_) {}
  }

  void _showNotifPopup(AppNotification notif, int extraCount, {VoidCallback? onOpen}) {
    _notifPopupEntry?.remove();
    _notifPopupEntry = null;

    HapticFeedback.mediumImpact();

    _notifPopupEntry = OverlayEntry(
      builder: (ctx) => _NotifPopup(
        notification: notif,
        extraCount: extraCount,
        onDismiss: _dismissNotifPopup,
        onOpen: onOpen ??
            () {
              _dismissNotifPopup();
              _openNotificationsScreen();
            },
      ),
    );

    Overlay.of(context).insert(_notifPopupEntry!);

    final shown = _notifPopupEntry;
    Future.delayed(const Duration(seconds: 6), () {
      if (mounted && identical(_notifPopupEntry, shown)) _dismissNotifPopup();
    });
  }

  void _dismissNotifPopup() {
    _notifPopupEntry?.remove();
    _notifPopupEntry = null;
  }

  Future<void> _openNotificationsScreen() async {
    final profileId = context.read<AuthProvider>().session?.profileId;
    if (profileId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => NotificationsScreen(userId: profileId)),
    );
    if (mounted) _pollNotifications();
  }

  void _selectTab(int i) {
    final leavingMessages = _index == _messagesTabIndex;
    setState(() => _index = i);
    if (leavingMessages) _refreshUnreadCount();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      PsychologistHomeTab(onOpenAgenda: () => _selectTab(1)),
      const AgendaTab(),
      const PatientsTab(),
      const PsychologistMessagesTab(),
      const PsychologistStatsTab(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: tabs),

      // FAB central : Mes patients
      floatingActionButton: Listener(
        onPointerDown: (_) => setState(() => _fabDown = true),
        onPointerUp: (_) => setState(() => _fabDown = false),
        onPointerCancel: (_) => setState(() => _fabDown = false),
        child: AnimatedScale(
          scale: _fabDown ? 0.92 : 1,
          duration: const Duration(milliseconds: 120),
          child: SizedBox(
            width: 66,
            height: 66,
            child: FloatingActionButton(
              onPressed: () => _selectTab(_fabTabIndex),
              backgroundColor:
                  _index == _fabTabIndex ? AppColors.tealDark : AppColors.teal,
              elevation: 0,
              shape: const CircleBorder(
                side: BorderSide(color: AppColors.background, width: 5),
              ),
              tooltip: 'Mes patients',
              child: const Icon(Icons.people_outline, color: Colors.white, size: 28),
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,

      // BottomAppBar : Accueil · Agenda   [FAB]   Messages · Stats
      bottomNavigationBar: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: BottomAppBar(
          color: AppColors.white,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: 70,
            child: Row(
              children: [
                _NavItem(
                  index: 0,
                  selectedIndex: _index,
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home,
                  label: 'Accueil',
                  onTap: () => _selectTab(0),
                ),
                _NavItem(
                  index: 1,
                  selectedIndex: _index,
                  icon: Icons.calendar_today_outlined,
                  selectedIcon: Icons.calendar_today,
                  label: 'Agenda',
                  onTap: () => _selectTab(1),
                ),
                const Spacer(),
                _NavItem(
                  index: 3,
                  selectedIndex: _index,
                  icon: Icons.chat_bubble_outline,
                  selectedIcon: Icons.chat_bubble,
                  label: 'Messages',
                  badge: _unreadCount,
                  onTap: () => _selectTab(3),
                ),
                _NavItem(
                  index: 4,
                  selectedIndex: _index,
                  icon: Icons.bar_chart_outlined,
                  selectedIcon: Icons.bar_chart,
                  label: 'Activité',
                  onTap: () => _selectTab(4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final int index;
  final int selectedIndex;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badge;
  final VoidCallback onTap;

  const _NavItem({
    required this.index,
    required this.selectedIndex,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badge = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = index == selectedIndex;
    final color = selected ? AppColors.teal : AppColors.muted;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        splashColor: AppColors.tealLight,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.1 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge', style: const TextStyle(fontSize: 10)),
                backgroundColor: AppColors.teal,
                child: Icon(
                  selected ? selectedIcon : icon,
                  color: color,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Banner pop-up animé

class _NotifPopup extends StatefulWidget {
  const _NotifPopup({
    required this.notification,
    required this.extraCount,
    required this.onDismiss,
    required this.onOpen,
  });

  final AppNotification notification;

  final int extraCount;
  final VoidCallback onDismiss;
  final VoidCallback onOpen;

  @override
  State<_NotifPopup> createState() => _NotifPopupState();
}

class _NotifPopupState extends State<_NotifPopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.4),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  IconData get _icon {
    switch (widget.notification.type) {
      case AppNotificationType.appointment:
        return Icons.calendar_today_outlined;
      case AppNotificationType.reminder:
        return Icons.alarm_outlined;
      case AppNotificationType.payment:
        return Icons.account_balance_wallet_outlined;
      case AppNotificationType.questionnaire:
      case AppNotificationType.questionnaireResult:
        return Icons.assignment_outlined;
      case AppNotificationType.system:
        return Icons.info_outline;
      case AppNotificationType.announcement:
        return Icons.campaign_outlined;
      case AppNotificationType.session:
        return Icons.videocam_outlined;
      case AppNotificationType.supportReply:
        return Icons.support_agent_outlined;
      case AppNotificationType.newMessage:
        return Icons.chat_bubble_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).viewPadding.top;
    final notif = widget.notification;

    return Positioned(
      top: topPadding + 8,
      left: 12,
      right: 12,
      child: FadeTransition(
        opacity: _fade,
        child: SlideTransition(
          position: _slide,
          child: Material(
              color: AppColors.tealDark,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(_icon, color: Colors.white, size: 21),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              notif.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                height: 1.25,
                              ),
                            ),
                            if (notif.message.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                notif.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  fontSize: 12.5,
                                  height: 1.35,
                                ),
                              ),
                            ],
                            if (widget.extraCount > 0) ...[
                              const SizedBox(height: 5),
                              Text(
                                widget.extraCount == 1
                                    ? '+ 1 autre notification'
                                    : '+ ${widget.extraCount} autres notifications',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: widget.onDismiss,
                        behavior: HitTestBehavior.opaque,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.close, size: 17, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ),
      ),
    );
  }
}
