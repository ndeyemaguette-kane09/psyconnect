import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';

class _Broadcast {
  final int id;
  final String title;
  final String message;
  final String audience;
  final DateTime sentAt;

  _Broadcast({
    required this.id,
    required this.title,
    required this.message,
    required this.audience,
    required this.sentAt,
  });

  factory _Broadcast.fromJson(Map<String, dynamic> j) => _Broadcast(
        id: (j['id'] as num).toInt(),
        title: j['title'] as String? ?? '',
        message: j['message'] as String? ?? '',
        audience: j['audience'] as String? ?? 'ALL',
        sentAt: j['sentAt'] != null
            ? DateTime.parse(j['sentAt'] as String)
            : DateTime.now(),
      );
}

// ecran "Annonces système" : affiche les broadcasts admin stockés en base
// dans user-service, filtrés selon le rôle de l'utilisateur connecté.
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key, this.lastSeen});

  // Date de la dernière consultation de l'écran, lue par l'appelant avant la
  // navigation. Les annonces postées après sont marquées comme non lues.
  final DateTime? lastSeen;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  final _api = ApiClient();
  final _storage = const FlutterSecureStorage();
  static const _readKey = 'read_broadcast_ids';

  bool _loading = true;
  Set<int> _readIds = {};
  String? _error;
  List<_Broadcast> _broadcasts = [];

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
      final json = await _api.get(ApiConstants.broadcasts);
      final list = (json as List)
          .map((e) => _Broadcast.fromJson(e as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
      final stored = await _storage.read(key: _readKey);
      final readIds = (stored ?? '')
          .split(',')
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      if (!mounted) return;
      setState(() {
        _readIds = readIds;
        _broadcasts = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Impossible de charger les annonces.';
        _loading = false;
      });
    }
  }

  bool _isUnread(_Broadcast b) {
    final seen = widget.lastSeen;
    return seen != null && b.sentAt.isAfter(seen) && !_readIds.contains(b.id);
  }

  Future<void> _open(_Broadcast b) async {
    if (!_readIds.contains(b.id)) {
      setState(() => _readIds = {..._readIds, b.id});
      try {
        await _storage.write(key: _readKey, value: _readIds.join(','));
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _AnnouncementDetailScreen(broadcast: b)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Annonces'),
        backgroundColor: AppColors.background,
        elevation: 0,
        foregroundColor: AppColors.text,
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 60),
        children: [AppErrorState(message: _error!, onRetry: _load)],
      );
    }

    if (_broadcasts.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 60),
        children: const [
          AppEmptyState(
            icon: Icons.campaign_outlined,
            title: 'Aucune annonce',
            message:
                'Les messages de l\'équipe PsyConnect apparaîtront ici.',
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 18),
          child: Text(
            'Les nouvelles de l\'équipe PsyConnect',
            style: TextStyle(fontSize: 15, color: AppColors.muted),
          ),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final b in _broadcasts)
                _BroadcastEntry(
                  broadcast: b,
                  unread: _isUnread(b),
                  onTap: () => _open(b),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

const _months = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

String _dateOf(_Broadcast b) {
  final d = b.sentAt;
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

class _BroadcastEntry extends StatelessWidget {
  const _BroadcastEntry({
    required this.broadcast,
    required this.unread,
    required this.onTap,
  });

  final _Broadcast broadcast;
  final bool unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    broadcast.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: unread ? FontWeight.w800 : FontWeight.w700,
                      color: AppColors.text,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _dateOf(broadcast),
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (unread) ...[
              const SizedBox(width: 10),
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: AppColors.teal,
                  shape: BoxShape.circle,
                ),
              ),
            ],
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded,
                color: AppColors.muted, size: 22),
          ],
        ),
      ),
    );
  }
}

class _AnnouncementDetailScreen extends StatelessWidget {
  const _AnnouncementDetailScreen({required this.broadcast});

  final _Broadcast broadcast;

  String get _audience {
    switch (broadcast.audience) {
      case 'PATIENTS':
        return 'aux patients';
      case 'PSYCHOLOGISTS':
        return 'aux psychologues';
      default:
        return 'à tous';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Annonce'),
        backgroundColor: AppColors.background,
        elevation: 0,
        foregroundColor: AppColors.text,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          Text(
            '${_dateOf(broadcast)}, $_audience',
            style: const TextStyle(fontSize: 14, color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          Text(
            broadcast.title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              height: 1.25,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            broadcast.message,
            style: const TextStyle(
              fontSize: 16.5,
              height: 1.6,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
