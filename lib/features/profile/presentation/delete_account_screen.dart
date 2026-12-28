import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';

/// Layar penuh Hapus Akun dan Data (`hapus_akun.png`).
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Hapus Akun')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hapus akun dan seluruh data?',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Tindakan ini menghapus data wajah, CV, riwayat tes kompetensi, dan pelacak lamaran secara permanen dan tidak dapat dibatalkan.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              InkWell(
                onTap: () => setState(() => _confirmed = !_confirmed),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _confirmed,
                        activeColor: AppColors.danger,
                        onChanged: (v) =>
                            setState(() => _confirmed = v == true),
                      ),
                      const Expanded(
                        child: Text(
                          'Saya memahami bahwa seluruh data saya akan dihapus permanen.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _confirmed
                      ? () {
                          widget.appState.resetAllData(signOutUser: true);
                          Navigator.of(context).popUntil((r) => r.isFirst);
                        }
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                  ).copyWith(
                    backgroundBuilder: (context, states, child) => DecoratedBox(
                      decoration: BoxDecoration(
                        color: states.contains(WidgetState.disabled)
                            ? AppColors.disabled
                            : AppColors.danger,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: child,
                    ),
                  ),
                  child: const Text('Hapus Akun Permanen'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Batal'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
