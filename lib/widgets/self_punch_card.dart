import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import 'hero_card.dart';

class SelfPunchCard extends StatelessWidget {
  const SelfPunchCard({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
    final isIn = appState.isClockedIn(user.id);
    final statusColor = isIn ? Colors.green.shade600 : Colors.orange.shade600;

    return HeroCard(
      title: isIn ? 'أنت مسجل دخول' : 'أنت مسجل خروج',
      subtitle: 'اليوم',
      color: statusColor,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: statusColor,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: () async {
            final punch = await appState.clock(user.id);
            if (punch != null && context.mounted) {
              final label = punch.type == PunchType.clockIn ? 'تسجيل دخول' : 'تسجيل خروج';
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم $label')));
            }
          },
          child: Text(isIn ? 'تسجيل خروج' : 'تسجيل دخول', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        ),
      ),
    );
  }
}
