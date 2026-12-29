import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:langkah_karier/app/theme/app_colors.dart';
import 'package:langkah_karier/app/theme/app_typography.dart';
import 'package:langkah_karier/core/widgets/editorial_stagger.dart';

/// Tata letak responsif standar untuk seluruh layar autentikasi VERUJI:
/// padding horizontal 24px, batas lebar 520px untuk tablet, aman terhadap keyboard & SafeArea,
/// dilengkapi Editorial Stagger (duration 1x) otomatis untuk seluruh elemen layar.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.header,
    required this.body,
    this.footer,
  });

  final Widget header;
  final Widget body;
  final Widget? footer;

  Widget _staggerBody(Widget content) {
    if (content is Column) {
      return Column(
        key: content.key,
        mainAxisAlignment: content.mainAxisAlignment,
        mainAxisSize: content.mainAxisSize,
        crossAxisAlignment: content.crossAxisAlignment,
        textDirection: content.textDirection,
        verticalDirection: content.verticalDirection,
        textBaseline: content.textBaseline,
        spacing: content.spacing,
        children: buildEditorialStaggerChildren(
          content.children,
          startIndex: 1,
        ),
      );
    }
    return EditorialStaggerItem(index: 1, child: content);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.authBackground,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                EditorialStaggerItem(index: 0, offsetY: 8, child: header),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: _staggerBody(body),
                  ),
                ),
                if (footer != null)
                  EditorialStaggerItem(
                    index: 5,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                      child: footer!,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Header navigasi minimalis tanpa elevasi/dekorasi berlebih (target sentuh 48×48).
class AuthHeader extends StatelessWidget {
  const AuthHeader({
    super.key,
    required this.title,
    this.onBack,
  });

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 20, 4),
      child: Row(
        children: [
          if (canPop || onBack != null)
            SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                tooltip: 'Kembali',
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  size: 22,
                  color: AppColors.authTextPrimary,
                ),
              ),
            )
          else
            const SizedBox(width: 12, height: 48),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.authTextPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Indikator progres 4 langkah horizontal dengan transisi halus:
/// 1. Metode daftar · 2. Verifikasi · 3. Lengkapi profil · 4. Registrasi wajah.
class AuthProgressIndicator extends StatelessWidget {
  const AuthProgressIndicator({
    super.key,
    required this.currentStep,
    this.totalSteps = 4,
  });

  /// Langkah aktif (1-indexed: `1..4`).
  final int currentStep;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 300);

    return Semantics(
      label: 'Langkah $currentStep dari $totalSteps',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: List.generate(totalSteps, (index) {
              final step = index + 1;
              final isCompleted = step < currentStep;
              final isActive = step == currentStep;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: index == totalSteps - 1 ? 0 : 8),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (isActive || isCompleted)
                          ? AppColors.authPrimary
                          : AppColors.authBorder,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Text(
            'Langkah $currentStep dari $totalSteps',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.authTextSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}

/// Kartu pemilihan metode autentikasi tersusun vertikal dengan indikator radio animasi.
class AuthMethodCard extends StatelessWidget {
  const AuthMethodCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final Widget icon;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);

    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $description',
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 74),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.authSelectedSurface
                  : AppColors.authSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.authPrimary : AppColors.authBorder,
                width: selected ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.authSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.authBorder),
                  ),
                  alignment: Alignment.center,
                  child: icon,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: AppColors.authTextPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 15.5,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        description,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.authTextSecondary,
                              fontSize: 13,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? AppColors.authPrimaryDark
                          : AppColors.authBorder,
                      width: selected ? 6.5 : 1.5,
                    ),
                    color: AppColors.authSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tombol aksi utama autentikasi:
/// tinggi 56px, radius 20px, gradien lime halus, skala tekan 0.98 (120ms),
/// feedback haptik, state loading, dan anti-klik ganda.
class PrimaryActionButton extends StatefulWidget {
  const PrimaryActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.showArrow = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool showArrow;

  @override
  State<PrimaryActionButton> createState() => _PrimaryActionButtonState();
}

class _PrimaryActionButtonState extends State<PrimaryActionButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.isLoading;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return GestureDetector(
      onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedScale(
        scale: (_pressed && !reduceMotion) ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: Ink(
            decoration: BoxDecoration(
              gradient: _enabled ? AppColors.authPrimaryGradient : null,
              color: _enabled ? null : AppColors.authBorder,
              borderRadius: BorderRadius.circular(20),
            ),
            child: InkWell(
              onTap: _enabled
                  ? () {
                      HapticFeedback.lightImpact();
                      widget.onPressed?.call();
                    }
                  : null,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                height: 56,
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                alignment: Alignment.center,
                child: widget.isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColors.authTextPrimary,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.label,
                            style:
                                Theme.of(context).textTheme.labelLarge?.copyWith(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: _enabled
                                          ? AppColors.authTextPrimary
                                          : AppColors.authTextSecondary,
                                    ),
                          ),
                          if (widget.showArrow) ...[
                            const SizedBox(width: 8),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 18,
                              color: _enabled
                                  ? AppColors.authTextPrimary
                                  : AppColors.authTextSecondary,
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CountryDialCode {
  const CountryDialCode({
    required this.code,
    required this.dialCode,
    required this.name,
  });

  final String code;
  final String dialCode;
  final String name;
}

const List<CountryDialCode> kAuthCountryCodes = [
  CountryDialCode(code: 'ID', dialCode: '+62', name: 'Indonesia'),
  CountryDialCode(code: 'MY', dialCode: '+60', name: 'Malaysia'),
  CountryDialCode(code: 'SG', dialCode: '+65', name: 'Singapura'),
  CountryDialCode(code: 'US', dialCode: '+1', name: 'Amerika Serikat'),
];

/// Input nomor WhatsApp dengan pemilih kode negara (default +62 Indonesia).
class PhoneNumberField extends StatelessWidget {
  const PhoneNumberField({
    super.key,
    required this.controller,
    required this.selectedCountry,
    required this.onCountryChanged,
    this.focusNode,
    this.errorText,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final CountryDialCode selectedCountry;
  final ValueChanged<CountryDialCode> onCountryChanged;
  final FocusNode? focusNode;
  final String? errorText;
  final ValueChanged<String>? onSubmitted;

  Future<void> _openCountryPicker(BuildContext context) async {
    final picked = await showModalBottomSheet<CountryDialCode>(
      context: context,
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pilih kode negara',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final item in kAuthCountryCodes)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      item.name,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    trailing: Text(
                      item.dialCode,
                      style: AppTypography.timer(
                        fontSize: 14,
                        color: item.dialCode == selectedCountry.dialCode
                            ? AppColors.authPrimaryDark
                            : AppColors.authTextSecondary,
                      ),
                    ),
                    onTap: () => Navigator.of(sheetCtx).pop(item),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) onCountryChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null && errorText!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Nomor WhatsApp',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.authTextPrimary,
                fontWeight: FontWeight.w500,
              ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 54,
          decoration: BoxDecoration(
            color: AppColors.authSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasError ? AppColors.authError : AppColors.authBorder,
              width: hasError ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: () => _openCountryPicker(context),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${selectedCountry.code} ${selectedCountry.dialCode}',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.authTextPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: AppColors.authTextSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              Container(width: 1, height: 24, color: AppColors.authBorder),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(14),
                  ],
                  onSubmitted: onSubmitted,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: AppColors.authTextPrimary,
                      ),
                  decoration: const InputDecoration(
                    hintText: '812 3456 7890',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 6 kotak input OTP individual dengan:
/// - auto-advance fokus, backspace ke kotak sebelumnya, dukungan tempel (paste) 6 digit,
/// - `AutofillHints.oneTimeCode`, keyboard numerik,
/// - animasi getar horizontal halus (shake) saat OTP tidak valid.
class OtpInputField extends StatefulWidget {
  const OtpInputField({
    super.key,
    required this.onChanged,
    required this.onCompleted,
    this.hasError = false,
    this.shakeRevision = 0,
    this.enabled = true,
  });

  final ValueChanged<String> onChanged;
  final ValueChanged<String> onCompleted;
  final bool hasError;
  final int shakeRevision;
  final bool enabled;

  @override
  State<OtpInputField> createState() => OtpInputFieldState();
}

class OtpInputFieldState extends State<OtpInputField>
    with SingleTickerProviderStateMixin {
  static const int _length = 6;
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  late final AnimationController _shakeController;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(_length, (_) => TextEditingController());
    _focusNodes = List.generate(_length, (_) => FocusNode());
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    for (final node in _focusNodes) {
      node.addListener(() {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(covariant OtpInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeRevision != oldWidget.shakeRevision) {
      final reduceMotion = MediaQuery.of(context).disableAnimations;
      if (!reduceMotion) {
        HapticFeedback.heavyImpact();
        _shakeController
          ..value = 0
          ..forward();
      }
    }
  }

  void clear() {
    for (final c in _controllers) {
      c.clear();
    }
    _focusNodes.first.requestFocus();
    widget.onChanged('');
  }

  String get _currentValue => _controllers.map((c) => c.text).join();

  void _handleInput(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');

    // Mendukung paste 2..6 digit sekaligus atau native OTP autofill!
    if (digits.length > 1) {
      for (var i = 0; i < _length; i++) {
        _controllers[i].text = i < digits.length ? digits[i] : '';
      }
      final targetIdx = math.min(digits.length, _length - 1);
      _focusNodes[targetIdx].requestFocus();
      final combined = _currentValue;
      widget.onChanged(combined);
      if (combined.length == _length) {
        widget.onCompleted(combined);
      }
      return;
    }

    if (digits.isEmpty) {
      _controllers[index].text = '';
      if (index > 0) {
        _focusNodes[index - 1].requestFocus();
      }
    } else {
      _controllers[index].text = digits;
      _controllers[index].selection = const TextSelection.collapsed(offset: 1);
      if (index < _length - 1) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }

    final combined = _currentValue;
    widget.onChanged(combined);
    if (combined.length == _length) {
      widget.onCompleted(combined);
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final n in _focusNodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        final offsetX =
            math.sin(_shakeController.value * math.pi * 4) * 7.0 *
                (1 - _shakeController.value);
        return Transform.translate(offset: Offset(offsetX, 0), child: child);
      },
      child: AutofillGroup(
        child: Row(
          children: List.generate(_length, (index) {
            final isFocused = _focusNodes[index].hasFocus;
            final hasValue = _controllers[index].text.isNotEmpty;
            final borderColor = widget.hasError
                ? AppColors.authError
                : isFocused
                    ? AppColors.authPrimary
                    : hasValue
                        ? AppColors.authPrimaryDark.withValues(alpha: 0.45)
                        : AppColors.authBorder;

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == _length - 1 ? 0 : 8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 56,
                  decoration: BoxDecoration(
                    color: widget.hasError
                        ? AppColors.authErrorSurface
                        : isFocused
                            ? AppColors.authSelectedSurface
                            : AppColors.authSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: borderColor,
                      width: (isFocused || widget.hasError) ? 1.6 : 1.0,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: KeyboardListener(
                    focusNode: FocusNode(skipTraversal: true),
                    onKeyEvent: (event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.backspace &&
                          _controllers[index].text.isEmpty &&
                          index > 0) {
                        _controllers[index - 1].clear();
                        _focusNodes[index - 1].requestFocus();
                        widget.onChanged(_currentValue);
                      }
                    },
                    child: TextField(
                      controller: _controllers[index],
                      focusNode: _focusNodes[index],
                      enabled: widget.enabled,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      autofillHints:
                          index == 0 ? const [AutofillHints.oneTimeCode] : null,
                      style: AppTypography.timer(
                        fontSize: 22,
                        color: AppColors.authTextPrimary,
                      ),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (v) => _handleInput(index, v),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

enum AuthMessageTone { error, success, info }

/// Pesan inline yang aksesibel (galat, sukses, atau informasi singkat).
class AuthInlineMessage extends StatelessWidget {
  const AuthInlineMessage({
    super.key,
    required this.message,
    this.tone = AuthMessageTone.error,
  });

  final String message;
  final AuthMessageTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (tone) {
      AuthMessageTone.error => (
          AppColors.authErrorSurface,
          AppColors.authError,
          Icons.error_outline_rounded,
        ),
      AuthMessageTone.success => (
          AppColors.authSuccessSurface,
          AppColors.authSuccess,
          Icons.check_circle_outline_rounded,
        ),
      AuthMessageTone.info => (
          AppColors.authSelectedSurface,
          AppColors.authPrimaryDark,
          Icons.info_outline_rounded,
        ),
    };

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: fg.withValues(alpha: 0.25)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.authTextPrimary,
                      fontSize: 13,
                      height: 1.4,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Indikator status loading / sukses verifikasi halus (animated checkmark).
class AuthLoadingState extends StatelessWidget {
  const AuthLoadingState({
    super.key,
    required this.label,
    this.isSuccess = false,
  });

  final String label;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isSuccess
            ? AppColors.authSuccessSurface
            : AppColors.authSelectedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSuccess
              ? AppColors.authSuccess.withValues(alpha: 0.35)
              : AppColors.authPrimary.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: isSuccess
                ? const Icon(
                    Icons.check_circle_rounded,
                    key: ValueKey('auth_ok'),
                    size: 20,
                    color: AppColors.authSuccess,
                  )
                : const SizedBox(
                    key: ValueKey('auth_wait'),
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.authPrimaryDark,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.authTextPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}

/// Menyamarkan nomor telepon atau alamat email untuk tampilan layar OTP.
String maskAuthDestination(String target, {required bool isEmail}) {
  final trimmed = target.trim();
  if (isEmail) {
    final parts = trimmed.split('@');
    if (parts.length != 2) return trimmed;
    final name = parts[0];
    final domain = parts[1];
    if (name.length <= 2) return '${name[0]}•••@$domain';
    return '${name.substring(0, 2)}•••${name[name.length - 1]}@$domain';
  }
  final digits = trimmed.replaceAll(RegExp(r'\s+'), '');
  if (digits.length <= 6) return digits;
  final prefix = digits.substring(0, math.min(6, digits.length - 3));
  final suffix = digits.substring(digits.length - 3);
  return '$prefix••••$suffix';
}
