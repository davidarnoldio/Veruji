import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/features/learn/data/module_material_data.dart';
import 'package:langkah_karier/features/learn/domain/module_material.dart';
import 'package:langkah_karier/features/learn/presentation/chapter_test_screen.dart';
import 'package:langkah_karier/features/level_map/domain/level_node.dart';

/// Layar penuh baca Materi Fondasi (`materi.png`) yang terstruktur, mendalam,
/// dan selaras 100% dengan soal yang akan diujikan.
class MaterialScreen extends StatefulWidget {
  const MaterialScreen({
    super.key,
    required this.appState,
    required this.levelNode,
    this.openedFromLevelMap = false,
  });

  final AppState appState;
  final LevelNode levelNode;
  final bool openedFromLevelMap;

  @override
  State<MaterialScreen> createState() => _MaterialScreenState();
}

class _MaterialScreenState extends State<MaterialScreen> {
  late final ModuleMaterial _material;
  final Set<int> _checkedItems = <int>{};

  @override
  void initState() {
    super.initState();
    _material = ModuleMaterialData.materialFor(
      track: widget.appState.selectedTrack ?? CareerTrack.frontend,
      level: widget.levelNode.level,
      fallbackTitle: widget.levelNode.title,
      fallbackSummary: widget.levelNode.topicSummary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalChecklist = _material.readinessChecklist.length;
    final checkedCount = _checkedItems.length;
    final checklistProgress =
        totalChecklist == 0 ? 1.0 : checkedCount / totalChecklist;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('Materi · Bab ${_material.level}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '~${_material.estimatedReadMinutes} mnt baca',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Divider(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  Text(
                    _material.title,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 10),
                  // Penanda keterkaitan langsung dengan soal
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _material.alignedTopics
                        .map(
                          (topic) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.mintSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Diujikan: $topic',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: const Border(
                        left: BorderSide(color: AppColors.primary, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Mengapa fondasi ini penting?',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _material.whyItMatters,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.55,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  for (var i = 0; i < _material.sections.length; i++) ...[
                    _MaterialSectionBlock(section: _material.sections[i]),
                    if (i != _material.sections.length - 1)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Divider(),
                      ),
                  ],
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Checklist kesiapan sebelum tes',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        '$checkedCount/$totalChecklist',
                        style: AppTypography.timer(
                          fontSize: 13,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: checklistProgress,
                      minHeight: 5,
                      backgroundColor: AppColors.border,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _material.readinessChecklist.length; i++)
                    InkWell(
                      onTap: () {
                        setState(() {
                          if (!_checkedItems.add(i)) {
                            _checkedItems.remove(i);
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _checkedItems.contains(i)
                              ? AppColors.mintSoft
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _checkedItems.contains(i)
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              size: 18,
                              color: _checkedItems.contains(i)
                                  ? AppColors.primary
                                  : AppColors.textMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _material.readinessChecklist[i],
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              decoration: const BoxDecoration(
                color: AppColors.background,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (widget.openedFromLevelMap) {
                      Navigator.of(context).pop();
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChapterTestScreen(
                          appState: widget.appState,
                          levelNode: widget.levelNode,
                        ),
                      ),
                    );
                  },
                  child: Text(
                    widget.openedFromLevelMap
                        ? 'Selesai Membaca · Kembali ke Level'
                        : 'Mulai Tes Bab ${_material.level}',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MaterialSectionBlock extends StatelessWidget {
  const _MaterialSectionBlock({required this.section});

  final MaterialSection section;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          section.heading,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 18),
        ),
        const SizedBox(height: 8),
        Text(
          section.explanation,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
                height: 1.6,
              ),
        ),
        if (section.codeExample != null &&
            section.codeExample!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: SelectableText(
              section.codeExample!,
              style: AppTypography.code(fontSize: 12.5),
            ),
          ),
        ],
        if (section.commonMistake != null &&
            section.commonMistake!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.lightbulb_outline,
                  size: 16,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sering keliru: ${section.commonMistake!}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textPrimary,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
