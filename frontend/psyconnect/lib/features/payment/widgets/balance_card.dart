import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.label,
    required this.amount,
    required this.loading,
  });

  final String label;
  final String amount;
  final bool loading;

  static const Color _card = Color(0xFF173D35);
  static const Color _soft = Color(0xFFB9CEC5);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 196,
      width: double.infinity,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 22, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 15,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: AppColors.gold,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(7.5),
                      bottom: Radius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'PsyConnect',
                    style: TextStyle(
                      color: AppColors.background,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.contactless_outlined, color: _soft, size: 26),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: _soft, fontSize: 14),
                ),
                const SizedBox(height: 4),
                loading
                    ? const SizedBox(
                        height: 30,
                        width: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: AppColors.background,
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              amount,
                              style: const TextStyle(
                                color: AppColors.background,
                                fontWeight: FontWeight.w800,
                                fontSize: 44,
                                height: 1.05,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'F CFA',
                            style: TextStyle(
                              color: _soft,
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
