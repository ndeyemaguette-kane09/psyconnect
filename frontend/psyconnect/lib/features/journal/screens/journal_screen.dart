import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';
import '../models/journal_models.dart';
import '../services/journal_service.dart';

// Journal privé du patient (CRUD). Le filtrage par utilisateur est fait
// côté backend via le token, aucun patientId n'est donc nécessaire ici.
class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  final _journalService = JournalService();

  bool _loading = true;
  String? _error;
  List<JournalEntry> _entries = [];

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
      final entries = await _journalService.getMyEntries();
      entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            e is ApiException ? e.message : 'Impossible de charger le journal.';
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({JournalEntry? entry}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _JournalEntrySheet(
        entry: entry,
        journalService: _journalService,
        onDelete: entry == null ? null : () => _delete(entry),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(JournalEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer cette entrée ?'),
        content: const Text('Cette action est définitive.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Supprimer',
                style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _journalService.deleteEntry(entry.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException ? e.message : 'Suppression impossible.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        foregroundColor: AppColors.text,
      ),
      floatingActionButton: _loading || _error != null || _entries.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              backgroundColor: AppColors.teal,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Nouvelle entrée',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.teal,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 60),
            child: AppErrorState(message: _error!, onRetry: _load),
          ),
        ],
      );
    }

    if (_entries.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 70),
            child: AppEmptyState(
              icon: Icons.book_outlined,
              title: 'Votre journal est vide',
              message: 'Vous seul y avez accès.',
              actionLabel: 'Écrire ma première entrée',
              onAction: () => _openEditor(),
            ),
          ),
        ],
      );
    }

    final children = <Widget>[
      Text('Mon journal', style: Theme.of(context).textTheme.displayMedium),
      const SizedBox(height: 6),
      const Row(
        children: [
          Icon(Icons.lock_outline, size: 15, color: AppColors.muted),
          SizedBox(width: 6),
          Text(
            'Vous seul y avez accès.',
            style: TextStyle(fontSize: 15, color: AppColors.muted),
          ),
        ],
      ),
      const SizedBox(height: 4),
    ];
    String? currentMonth;
    for (final entry in _entries) {
      final d = entry.createdAt;
      final monthName = _kMonths[d.month - 1];
      final month =
          '${monthName[0].toUpperCase()}${monthName.substring(1)} ${d.year}';
      if (month != currentMonth) {
        currentMonth = month;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(0, 28, 0, 4),
          child: Text(
            month,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
            ),
          ),
        ));
      }
      children.add(_JournalEntryRow(
        entry: entry,
        onTap: () => _openEditor(entry: entry),
      ));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 110),
      children: children,
    );
  }
}

const _moodColors = {
  1: Color(0xFFB5532F),
  2: Color(0xFFC97B54),
  3: Color(0xFFD2A04A),
  4: Color(0xFF6E9384),
  5: Color(0xFF1E4D43),
};

class _MoodShape extends StatelessWidget {
  const _MoodShape({required this.rating, this.size = 36});

  final int rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final width = size * 0.82;
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Container(
          width: width,
          height: size,
          decoration: BoxDecoration(
            color: _moodColors[rating] ?? AppColors.gold,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(width / 2),
              bottom: Radius.circular(size * 0.12),
            ),
          ),
        ),
      ),
    );
  }
}

const _moodLabels = {
  1: 'Très difficile',
  2: 'Difficile',
  3: 'Neutre',
  4: 'Plutôt bien',
  5: 'Très bien',
};

String _moodLabel(int rating) => _moodLabels[rating] ?? 'Neutre';

class _MoodScale extends StatelessWidget {
  const _MoodScale({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(5, (i) {
        final rating = i + 1;
        final selected = value == rating;
        return Expanded(
          child: Semantics(
            button: true,
            selected: selected,
            label: '${_moodLabel(rating)}, $rating sur 5',
            child: InkWell(
              onTap: () => onChanged(selected ? null : rating),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: selected ? AppColors.text : Colors.transparent,
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: _MoodShape(rating: rating, size: 38),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 34,
                      child: Text(
                        _moodLabel(rating),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.3,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w500,
                          color: selected ? AppColors.text : AppColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

const _kMonths = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

const _kWeekdays = [
  'Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche',
];

class _JournalEntryRow extends StatelessWidget {
  const _JournalEntryRow({required this.entry, required this.onTap});

  final JournalEntry entry;
  final VoidCallback onTap;

  String get _formattedDate {
    final d = entry.createdAt;
    return '${_kWeekdays[d.weekday - 1]} ${d.day} à '
        '${d.hour} h ${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final mood = entry.moodRating;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 34,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: mood == null
                    ? Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 5, left: 6),
                        decoration: const BoxDecoration(
                          color: AppColors.borderStrong,
                          shape: BoxShape.circle,
                        ),
                      )
                    : Align(
                        alignment: Alignment.topLeft,
                        child: _MoodShape(rating: mood, size: 22),
                      ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mood == null
                        ? _formattedDate
                        : '$_formattedDate, ${_moodLabel(mood).toLowerCase()}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.55,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// Feuille de création / édition

class _JournalEntrySheet extends StatefulWidget {
  const _JournalEntrySheet({
    this.entry,
    required this.journalService,
    this.onDelete,
  });

  final JournalEntry? entry;
  final JournalService journalService;
  final VoidCallback? onDelete;

  @override
  State<_JournalEntrySheet> createState() => _JournalEntrySheetState();
}

class _JournalEntrySheetState extends State<_JournalEntrySheet> {
  late final TextEditingController _controller;
  int? _moodRating;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.entry?.content ?? '');
    _moodRating = widget.entry?.moodRating;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final content = _controller.text.trim();
    if (content.isEmpty) {
      setState(() => _error = 'Écrivez quelque chose avant d\'enregistrer.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });

    final request = CreateJournalEntryRequest(
      content: content,
      moodRating: _moodRating,
    );

    try {
      if (widget.entry == null) {
        await widget.journalService.createEntry(request);
      } else {
        await widget.journalService.updateEntry(widget.entry!.id, request);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : 'Enregistrement impossible.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.entry != null;
    final theme = Theme.of(context);

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEditing ? 'Modifier l\'entrée' : 'Nouvelle entrée',
                style: theme.textTheme.displaySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.lock_outline,
                      size: 14, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Vous seul avez accès à ce journal.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),
              const Text(
                'Votre humeur aujourd’hui (facultatif)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 10),
              _MoodScale(
                value: _moodRating,
                onChanged: (v) => setState(() => _moodRating = v),
              ),

              const SizedBox(height: 22),
              TextField(
                controller: _controller,
                maxLines: 7,
                minLines: 5,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 16.5, height: 1.5),
                decoration: const InputDecoration(
                  hintText: 'Comment s’est passée votre journée ?',
                  alignLabelWithHint: true,
                  fillColor: AppColors.background,
                  contentPadding: EdgeInsets.all(16),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: const TextStyle(
                      color: AppColors.danger, fontSize: 14.5),
                ),
              ],

              const SizedBox(height: 22),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Colors.white),
                      )
                    : const Text('Enregistrer'),
              ),
              if (isEditing && widget.onDelete != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () {
                          Navigator.of(context).pop(false);
                          widget.onDelete!();
                        },
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  child: const Text('Supprimer cette entrée'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
