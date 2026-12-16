import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_ui.dart';
import '../models/journal_models.dart';
import '../services/journal_service.dart';

const _dayLetters = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

const _moodWords = {
  1: 'très difficile',
  2: 'difficile',
  3: 'neutre',
  4: 'plutôt bien',
  5: 'très bien',
};

class MoodSparkline extends StatelessWidget {
  const MoodSparkline({super.key, required this.values});

  final List<double?> values;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 24,
      child: CustomPaint(painter: _MoodPainter(values, strokeWidth: 2)),
    );
  }
}

class _MoodPainter extends CustomPainter {
  _MoodPainter(this.values, {this.strokeWidth = 2.5, this.dotRadius = 0});

  final List<double?> values;
  final double strokeWidth;
  final double dotRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final step = values.length > 1 ? size.width / (values.length - 1) : 0.0;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) continue;
      final y = size.height - (v - 1) / 4 * size.height;
      points.add(Offset(i * step, y));
    }
    final line = Paint()
      ..color = AppColors.teal
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (points.length > 1) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, line);
    }
    final dot = Paint()..color = AppColors.teal;
    for (final p in points) {
      canvas.drawCircle(p, dotRadius > 0 ? dotRadius : strokeWidth, dot);
    }
  }

  @override
  bool shouldRepaint(_MoodPainter old) => old.values != values;
}

class MoodProgressScreen extends StatefulWidget {
  const MoodProgressScreen({super.key});

  @override
  State<MoodProgressScreen> createState() => _MoodProgressScreenState();
}

class _MoodProgressScreenState extends State<MoodProgressScreen> {
  final _service = JournalService();
  bool _loading = true;
  bool _failed = false;
  List<JournalEntry> _entries = [];
  int _days = 7;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final entries = await _service.getMyEntries();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  List<DateTime> get _range {
    final today = DateTime.now();
    return List.generate(_days, (i) {
      final d = today.subtract(Duration(days: _days - 1 - i));
      return DateTime(d.year, d.month, d.day);
    });
  }

  double? _moodOn(DateTime day) {
    final moods = _entries
        .where((e) =>
            e.moodRating != null &&
            e.createdAt.year == day.year &&
            e.createdAt.month == day.month &&
            e.createdAt.day == day.day)
        .map((e) => e.moodRating!)
        .toList();
    if (moods.isEmpty) return null;
    return moods.reduce((a, b) => a + b) / moods.length;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes progrès')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
              ? AppErrorState(
                  message: 'Impossible de charger votre journal.',
                  onRetry: _load,
                )
              : _buildContent(),
    );
  }

  Widget _buildContent() {
    final days = _range;
    final values = days.map(_moodOn).toList();
    final noted = values.whereType<double>().toList();
    final average =
        noted.isEmpty ? null : noted.reduce((a, b) => a + b) / noted.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Row(
          children: [
            _RangeTab(
              label: '7 jours',
              selected: _days == 7,
              onTap: () => setState(() => _days = 7),
            ),
            const SizedBox(width: 22),
            _RangeTab(
              label: '30 jours',
              selected: _days == 30,
              onTap: () => setState(() => _days = 30),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (noted.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              "Aucune humeur notée sur cette période. Écrivez dans votre "
              'journal pour voir votre courbe se dessiner.',
              style:
                  TextStyle(fontSize: 15, height: 1.5, color: AppColors.muted),
            ),
          )
        else ...[
          Text(
            'Humeur moyenne : ${_moodWords[average!.round()]}',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${noted.length} jour${noted.length > 1 ? 's' : ''} noté'
            '${noted.length > 1 ? 's' : ''} sur $_days',
            style: const TextStyle(fontSize: 14, color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            child: Column(
              children: [
                SizedBox(
                  height: 150,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _MoodPainter(values,
                        strokeWidth: 2.5, dotRadius: _days == 7 ? 4.5 : 3),
                  ),
                ),
                if (_days == 7) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final d in days)
                        Text(
                          _dayLetters[d.weekday - 1],
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.muted),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            "La courbe reprend l'humeur que vous choisissez dans votre "
            'journal. Elle reste visible par vous seul.',
            style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.muted),
          ),
        ],
      ],
    );
  }
}

class _RangeTab extends StatelessWidget {
  const _RangeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.teal : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? AppColors.text : AppColors.muted,
          ),
        ),
      ),
    );
  }
}
