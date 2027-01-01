import 'package:flutter/material.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';

/// Input khusus soal lengkapi sintaks menggunakan font JetBrains Mono.
class CodeCompletionField extends StatelessWidget {
  const CodeCompletionField({
    super.key,
    required this.codeBefore,
    required this.codeAfter,
    required this.controller,
    this.onChanged,
    this.enabled = true,
  });

  final String codeBefore;
  final String codeAfter;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (codeBefore.isNotEmpty)
            SelectableText(codeBefore, style: AppTypography.code()),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            enabled: enabled,
            onChanged: onChanged,
            style: AppTypography.code(color: AppColors.blue),
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              hintText: 'Tulis potongan sintaks di sini',
              hintStyle: AppTypography.code(
                color: AppColors.textMuted,
                fontWeight: FontWeight.w400,
              ),
              fillColor: AppColors.surface,
              isDense: true,
            ),
          ),
          if (codeAfter.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(codeAfter, style: AppTypography.code()),
          ],
        ],
      ),
    );
  }
}
