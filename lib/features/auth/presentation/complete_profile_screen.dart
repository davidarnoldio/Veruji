import 'package:flutter/material.dart';
import 'package:langkah_karier/app/state/app_state.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/features/auth/data/veruji_otp_service.dart';
import 'package:langkah_karier/features/auth/presentation/face_registration_screen.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_components.dart';
import 'package:langkah_karier/features/auth/presentation/widgets/auth_page_transition.dart';

/// Langkah 3 Registrasi — Lengkapi Profil & Buat Kata Sandi sebelum Registrasi Wajah.
class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({
    super.key,
    required this.appState,
    this.authMethod = AuthMethod.google,
    this.prefilledName,
    this.prefilledEmail,
  });

  final AppState appState;
  final AuthMethod authMethod;
  final String? prefilledName;
  final String? prefilledEmail;

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  late final TextEditingController _nameController;
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _privacyAccepted = false;
  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.prefilledName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _continueToFaceRegistration() async {
    if (_isSubmitting) return;
    final name = _nameController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (name.length < 2) {
      setState(() => _error = 'Masukkan nama lengkap Anda.');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Kata sandi minimal 8 karakter.');
      return;
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(password) ||
        !RegExp(r'\d').hasMatch(password)) {
      setState(
        () => _error = 'Kata sandi harus memuat kombinasi huruf dan angka.',
      );
      return;
    }
    if (password != confirmPassword) {
      setState(() => _error = 'Konfirmasi kata sandi tidak cocok.');
      return;
    }
    if (!_privacyAccepted) {
      setState(
        () => _error =
            'Setujui persetujuan privasi untuk melanjutkan pendaftaran.',
      );
      return;
    }

    final email = (widget.prefilledEmail ?? '').trim();

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final authError = await widget.appState.completeProfileAndSetPassword(
      name: name,
      email: email,
      password: password,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (authError != null) {
      setState(() => _error = authError);
      return;
    }

    Navigator.of(context).pushReplacement(
      AuthPageTransition<void>(
        builder: (_) => FaceRegistrationScreen(
          appState: widget.appState,
          pendingName: name,
          pendingEmail: email,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      header: const AuthHeader(title: 'Daftar Akun'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AuthProgressIndicator(currentStep: 3, totalSteps: 4),
          const SizedBox(height: 28),
          Text(
            'Lengkapi profil Anda',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.authTextPrimary,
                  height: 1.2,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Lengkapi data diri dan buat kata sandi untuk masuk kembali nanti.',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 15,
                  height: 1.45,
                ),
          ),
          const SizedBox(height: 24),
          Text(
            'Nama lengkap',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Masukkan nama lengkap'),
          ),
          const SizedBox(height: 16),
          Text(
            'Buat kata sandi',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              hintText: 'Minimal 8 karakter (huruf & angka)',
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                  color: AppColors.authTextSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Konfirmasi kata sandi',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _confirmPasswordController,
            obscureText: _obscureConfirmPassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              hintText: 'Ulangi kata sandi Anda',
              suffixIcon: IconButton(
                onPressed: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword,
                ),
                icon: Icon(
                  _obscureConfirmPassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                  color: AppColors.authTextSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          InkWell(
            onTap: () => setState(() => _privacyAccepted = !_privacyAccepted),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.authSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.authBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: _privacyAccepted,
                    activeColor: AppColors.authPrimaryDark,
                    onChanged: (v) =>
                        setState(() => _privacyAccepted = v == true),
                  ),
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 10, right: 6),
                      child: Text(
                        'Saya menyetujui pengolahan data wajah, suara, dan CV secara aman. Saya dapat menghapus akun kapan saja.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.authTextSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            AuthInlineMessage(message: _error!, tone: AuthMessageTone.error),
          ],
        ],
      ),
      footer: PrimaryActionButton(
        label: 'Lanjutkan',
        showArrow: true,
        isLoading: _isSubmitting,
        onPressed: _continueToFaceRegistration,
      ),
    );
  }
}
