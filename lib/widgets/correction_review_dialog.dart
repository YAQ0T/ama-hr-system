import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';

Future<void> showReviewCorrectionDialog({
  required BuildContext context,
  required AppState appState,
  required CorrectionRequest correction,
}) async {
  final requester = appState.findUser(correction.userId);
  final suggestion = [
    if (correction.suggestedIn != null) 'In: ${formatTime(correction.suggestedIn!)}',
    if (correction.suggestedOut != null) 'Out: ${formatTime(correction.suggestedOut!)}',
  ];
  final noteText = (correction.note ?? '').trim().isNotEmpty ? correction.note!.trim() : 'No note provided';
  final messenger = ScaffoldMessenger.of(context);

  await showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(requester?.name ?? 'Correction request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(noteText),
          const SizedBox(height: 8),
          Text('Requested ${formatDate(correction.createdAt)} at ${formatTime(correction.createdAt)}'),
          if (suggestion.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Suggested: ${suggestion.join(' · ')}'),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        TextButton(
          onPressed: () async {
            await appState.actOnCorrection(correctionId: correction.id, status: CorrectionStatus.rejected);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
            messenger.showSnackBar(const SnackBar(content: Text('Correction declined')));
          },
          child: const Text('Decline'),
        ),
        FilledButton(
          onPressed: () async {
            await appState.actOnCorrection(correctionId: correction.id, status: CorrectionStatus.approved);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
            messenger.showSnackBar(const SnackBar(content: Text('Correction approved')));
          },
          child: const Text('Approve'),
        ),
      ],
    ),
  );
}
