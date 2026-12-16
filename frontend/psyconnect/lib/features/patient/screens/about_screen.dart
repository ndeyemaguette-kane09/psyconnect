import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('À propos de PsyConnect'),
        backgroundColor: AppColors.background,
        elevation: 0,
        foregroundColor: AppColors.text,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          Row(
            children: [
              Container(
                width: 18,
                height: 22,
                decoration: const BoxDecoration(
                  color: AppColors.gold,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(9),
                    bottom: Radius.circular(2),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'PsyConnect Sénégal',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _Paragraph(
            'PsyConnect met en relation des patients et des psychologues '
            'vérifiés au Sénégal, au cabinet ou à distance.',
          ),
          const _Heading('Vos données'),
          const _Paragraph(
            'Votre journal n’est visible que par vous. Vos messages, '
            'seulement par vous et votre psychologue. Le mode anonyme '
            'masque votre nom.',
          ),
          const _Heading('En cas d’urgence'),
          const Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'SAMU '),
                TextSpan(
                  text: '1515',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: ', Police '),
                TextSpan(
                  text: '17',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: ', Pompiers '),
                TextSpan(
                  text: '18',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: '.'),
              ],
            ),
            style: TextStyle(
              fontSize: 16,
              height: 1.6,
              color: AppColors.textSecondary,
            ),
          ),
          const _Heading('Nous contacter'),
          const SelectableText(
            'admin@psyconnect.sn\n+221 77 125 36 82',
            style: TextStyle(
              fontSize: 16,
              height: 1.6,
              fontWeight: FontWeight.w700,
              color: AppColors.teal,
            ),
          ),
          const SizedBox(height: 32),
          const Text(
            'Version 1.0.0',
            style: TextStyle(fontSize: 14, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: AppColors.text,
        ),
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        height: 1.6,
        color: AppColors.textSecondary,
      ),
    );
  }
}
