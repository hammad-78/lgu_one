import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// The AI moderation verdict on a post, for admins: what the AI decided and
/// why. Written by Cloud Functions to `moderation/{board}_{itemId}`, where
/// [board] is `lost_found` or `ventures`. Shows nothing until there is one.
class AiVerdictNote extends StatelessWidget {
  final String board;
  final String itemId;

  const AiVerdictNote({super.key, required this.board, required this.itemId});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('moderation')
          .doc('${board}_$itemId')
          .snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        if (data == null) return const SizedBox.shrink();

        final outcome = (data['outcome'] ?? '').toString();
        final reason = (data['reason'] ?? '').toString().trim();
        final afterEdit = data['afterEdit'] == true;
        final confidence = data['confidence'];
        final percent = confidence is num
            ? ' ${(confidence * 100).round()}%'
            : '';

        final (IconData icon, Color color, String label) = switch (outcome) {
          'approve' => (Icons.verified_outlined, Colors.green, 'AI approved'),
          'reject' => (Icons.block, Colors.red, 'AI rejected'),
          'review' => (Icons.help_outline, Colors.orange, 'AI unsure'),
          'error' => (Icons.error_outline, Colors.grey, 'AI check failed'),
          _ => (Icons.smart_toy_outlined, Colors.grey, 'AI'),
        };
        final text = [
          '$label${outcome == 'error' ? '' : percent}'
              '${afterEdit ? ' (after edit)' : ''}',
          if (reason.isNotEmpty) reason,
        ].join(': ');

        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    color: color.withValues(alpha: 0.95),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
