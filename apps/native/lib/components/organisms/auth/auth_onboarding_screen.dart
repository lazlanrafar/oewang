import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:oewang/components/atoms/button.dart';
import 'package:oewang/components/atoms/inputs/input.dart';
import 'package:oewang/components/molecules/page_app_bar.dart';
import 'package:oewang/components/organisms/auth/auth_onboarding_view_model.dart';
import 'package:oewang/components/organisms/settings/currency/settings_currency_picker_screen.dart';
import 'package:oewang/components/organisms/settings/profile/settings_user_profile_header.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_radius.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/domain/models/currency.dart';

final onboardingViewModelProvider =
    ChangeNotifierProvider.autoDispose<OnboardingViewModel>(
      (ref) => OnboardingViewModel(
        auth: ref.watch(authRepositoryProvider),
        workspaces: ref.watch(workspacesRepositoryProvider),
      ),
    );

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({this.another = false, super.key});

  /// Opened from the workspace switcher by a user who already has one: it
  /// goes home in the new workspace when done (MOB-3).
  final bool another;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _nameCtl = TextEditingController();

  @override
  void dispose() {
    _nameCtl.dispose();
    super.dispose();
  }

  Future<void> _openCurrencyPicker() async {
    final picked = await Navigator.of(context).push<CurrencyInfo>(
      MaterialPageRoute(builder: (_) => const CurrencyPickerScreen()),
    );
    if (picked != null && mounted) {
      ref.read(onboardingViewModelProvider).setCurrency(picked);
    }
  }

  Future<void> _submit() async {
    final vm = ref.read(onboardingViewModelProvider);
    final session = await vm.submit();
    if (!mounted || session == null) return;
    // Entering the new workspace registers the device for push there.
    await ref.read(sessionControllerProvider.notifier).enter(session);
    if (!mounted || !widget.another) return;
    ref.invalidate(userProfileProvider);
    context.go(AppRoutes.trans);
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(onboardingViewModelProvider);
    final palette = context.palette;
    final c = vm.currency;

    return Scaffold(
      appBar: PageAppBar(
        title: widget.another ? 'New workspace' : 'Create workspace',
      ),
      body: SafeArea(
        // Scrolls when the keyboard leaves too little room (a small phone,
        // an error line); otherwise Continue stays at the bottom.
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(OewangSpacing.xl),
              sliver: SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Tell us about your workspace',
                      style: OewangFonts.sans(
                        color: palette.mutedForeground,
                        fontSize: OewangFonts.footnote,
                      ),
                    ),
                    const SizedBox(height: OewangSpacing.lg),
                    Input(
                      controller: _nameCtl,
                      label: 'Workspace name',
                      hintText: 'My Company',
                      variant: InputVariant.outlined,
                      onChanged: vm.setName,
                    ),
                    const SizedBox(height: OewangSpacing.lg),
                    Text(
                      'Base currency',
                      style: OewangFonts.sans(
                        color: palette.foreground,
                        fontSize: OewangFonts.footnote,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: _openCurrencyPicker,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: palette.background,
                          border: Border.all(color: palette.border),
                        ),
                        child: Text(
                          '${c.code} - ${c.country} (${c.symbol})',
                          style: OewangFonts.sans(color: palette.foreground),
                        ),
                      ),
                    ),
                    if (vm.errorMessage != null) ...[
                      const SizedBox(height: OewangSpacing.md),
                      Text(
                        vm.errorMessage!,
                        textAlign: TextAlign.center,
                        style: OewangFonts.sans(
                          color: OewangColors.coral,
                          fontSize: OewangFonts.footnote,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Button(
                      label: 'Continue',
                      loading: vm.submitting,
                      onPressed: vm.canSubmit ? _submit : null,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
