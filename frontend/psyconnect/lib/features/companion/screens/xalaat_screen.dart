import 'package:flutter/material.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../patient/screens/emergency_screen.dart';
import '../models/companion_models.dart';
import '../services/companion_service.dart';

// flagged sert seulement à l'affichage
class _DisplayMessage {
  _DisplayMessage({
    required this.role,
    required this.content,
    this.flagged = false,
  });

  final String role; // 'user' ou 'assistant'
  final String content;
  final bool flagged;
}

const _greeting =
    "Bonjour, je suis Xalaat (« pensée, réflexion » en wolof). Je "
    "suis là pour t'aider à te préparer avant ta première consultation : "
    "mettre des mots sur ce que tu ressens, répondre à tes questions sur le "
    "déroulement d'une thérapie, ou juste discuter si tu en as besoin. Je ne "
    "suis pas un professionnel de santé et je ne remplace pas un "
    "psychologue.";

class XalaatScreen extends StatefulWidget {
  const XalaatScreen({super.key});

  @override
  State<XalaatScreen> createState() => _XalaatScreenState();
}

class _XalaatScreenState extends State<XalaatScreen> {
  final _companionService = CompanionService();
  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  final List<_DisplayMessage> _messages = [];
  final List<CompanionTurn> _history = [
    const CompanionTurn(role: 'assistant', content: _greeting),
  ];

  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final content = _textController.text.trim();
    if (content.isEmpty || _sending) return;

    // historique d'avant ce message, le backend ajoute message lui-même
    final historyBeforeSend = List<CompanionTurn>.from(_history);

    setState(() {
      _messages.add(_DisplayMessage(role: 'user', content: content));
      _history.add(CompanionTurn(role: 'user', content: content));
      _textController.clear();
      _sending = true;
      _error = null;
    });
    _scrollToBottom();

    try {
      final response = await _companionService.chat(
        message: content,
        history: historyBeforeSend,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(_DisplayMessage(
          role: 'assistant',
          content: response.reply,
          flagged: response.flagged,
        ));
        _history.add(CompanionTurn(role: 'assistant', content: response.reply));
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException
            ? e.message
            : "Xalaat n'a pas pu répondre, réessaie dans un instant.";
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.text,
        elevation: 0,
        titleSpacing: 0,
        title: const Row(
          children: [
            Icon(Icons.chat_bubble_outline_rounded,
                color: AppColors.teal, size: 24),
            SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Xalaat',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                Text('« pensée » en wolof',
                    style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _buildMessageList()),
            if (_error != null) _buildErrorBanner(),
            _buildComposer(),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      itemCount: _messages.length + 1 + (_sending ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == 0) {
          return const _ConfidentialNote();
        }
        if (i == _messages.length + 1) {
          return const _TypingBubble();
        }
        return _MessageBubble(message: _messages[i - 1]);
      },
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppColors.background,
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(_error!,
                style: const TextStyle(fontSize: 14, color: AppColors.danger)),
          ),
        ],
      ),
    );
  }

  Widget _buildComposer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      color: AppColors.background,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _textController,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: 'Écrire à Xalaat',
                filled: true,
                fillColor: AppColors.white,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(26),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(26),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(26),
                  borderSide: const BorderSide(color: AppColors.teal),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: _sending ? null : _send,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.teal,
              foregroundColor: AppColors.white,
              fixedSize: const Size(50, 50),
            ),
            icon: _sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.white),
                  )
                : const Icon(Icons.send_rounded, size: 21),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _DisplayMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.flagged) {
      return const _FlaggedBubble();
    }

    final isMine = message.role == 'user';

    if (!isMine) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18, right: 12),
        child: Text(
          message.content,
          style: const TextStyle(
            fontSize: 16.5,
            height: 1.55,
            color: AppColors.text,
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 18, left: 40),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          color: AppColors.teal,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(
          message.content,
          style: const TextStyle(
            fontSize: 16,
            height: 1.4,
            color: AppColors.white,
          ),
        ),
      ),
    );
  }
}

// réponse du garde-fou, mise en avant pour que les numéros d'urgence se voient
class _FlaggedBubble extends StatelessWidget {
  const _FlaggedBubble();

  static const _background = Color(0xE6060C09);
  static const _soft = Color(0xFFC9C3B8);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _background,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.shield_outlined, size: 16, color: _soft),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Message de l'équipe PsyConnect, pas de l'IA",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _soft,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Tu n’as pas à porter ça seul·e.',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.background,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Ce que tu vis compte, et tu as bien fait de l’écrire. '
            'Parle à quelqu’un maintenant : un psychologue de garde peut '
            't’écouter tout de suite, gratuitement.',
            style: TextStyle(
              fontSize: 16,
              height: 1.5,
              color: Color(0xFFE6E1D8),
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.background,
              foregroundColor: AppColors.text,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const EmergencyScreen()),
            ),
            icon: const Icon(Icons.phone_outlined, size: 18),
            label: const Text('Parler à un psychologue'),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _NumberTag(label: 'SAMU', number: '1515'),
              _NumberTag(label: 'Police', number: '17'),
              _NumberTag(label: 'Pompiers', number: '18'),
              _NumberTag(label: 'Numéro vert', number: '800 00 50 50'),
            ],
          ),
        ],
      ),
    );
  }
}

class _NumberTag extends StatelessWidget {
  const _NumberTag({required this.label, required this.number});

  final String label;
  final String number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: const TextStyle(color: _FlaggedBubble._soft),
            ),
            TextSpan(
              text: number,
              style: const TextStyle(
                color: AppColors.background,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 14),
      ),
    );
  }
}

class _ConfidentialNote extends StatelessWidget {
  const _ConfidentialNote();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 22),
      child: Text(
        "Rien n'est enregistré. Xalaat ne remplace pas un psychologue.",
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13.5,
          color: AppColors.muted,
          height: 1.45,
        ),
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 10),
          Text(
            'Xalaat réfléchit…',
            style: TextStyle(fontSize: 14.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
