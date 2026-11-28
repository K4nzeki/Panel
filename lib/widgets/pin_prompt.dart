import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/privacy.dart';
import '../theme.dart';

/// Hide Lock's PIN entry: digits only, 4 to 8 of them, hidden as typed.

TextField _pinField({
  required TextEditingController controller,
  String? label,
  String? error,
  bool autofocus = true,
  ValueChanged<String>? onSubmitted,
}) =>
    TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 8,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: const TextStyle(fontSize: 24, letterSpacing: 8),
      decoration: InputDecoration(
        labelText: label,
        errorText: error,
        counterText: '',
      ),
      onSubmitted: onSubmitted,
    );

/// Asks for a new PIN twice. Returns it, or null when cancelled.
Future<String?> promptNewPin(BuildContext context) {
  final first = TextEditingController();
  final second = TextEditingController();
  String? error;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      void submit() {
        final a = first.text.trim(), b = second.text.trim();
        if (a.length < 4) {
          setState(() => error = 'Use at least 4 digits');
        } else if (a != b) {
          setState(() => error = "The two PINs don't match");
        } else {
          Navigator.of(ctx).pop(a);
        }
      }

      return AlertDialog(
        title: const Text('Set a PIN'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('It unlocks hidden titles. Panel can’t recover a '
              'forgotten PIN — removing the lock then needs it too.'),
          const SizedBox(height: 16),
          _pinField(controller: first, label: 'PIN'),
          const SizedBox(height: 8),
          _pinField(
              controller: second,
              label: 'Again',
              autofocus: false,
              error: error,
              onSubmitted: (_) => submit()),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel')),
          FilledButton(onPressed: submit, child: const Text('Save')),
        ],
      );
    }),
  );
  // The controllers aren't disposed here: the dialog still shows them while
  // it animates away. They're garbage collected with it.
}

/// Asks for the PIN. [unlock]: unlocks hidden titles for this session;
/// otherwise only checks it (e.g. before removing the lock). Returns
/// whether it was right.
Future<bool> askPin(BuildContext context, WidgetRef ref,
    {String title = 'Enter PIN', bool unlock = true}) async {
  final field = TextEditingController();
  String? error;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      void submit() {
        final n = ref.read(hideLockProvider.notifier);
        final right = unlock ? n.unlock(field.text) : n.verify(field.text);
        if (right) {
          Navigator.of(ctx).pop(true);
          return;
        }
        HapticFeedback.heavyImpact();
        final wait = n.retryIn;
        field.clear();
        setState(() => error = wait != null
            ? 'Too many tries. Wait ${wait.inSeconds + 1} s'
            : 'Wrong PIN');
      }

      return AlertDialog(
        title: Text(title),
        content: _pinField(
            controller: field, error: error, onSubmitted: (_) => submit()),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(onPressed: submit, child: const Text('Unlock')),
        ],
      );
    }),
  );
  return ok == true;
}

/// Covers the app while Hide Lock's "Lock the app" is on and it's locked
/// (on launch, and after it went to the background).
class AppLockGate extends ConsumerWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(hideLockProvider.select((s) => s.requiresAppUnlock));
    return Stack(children: [
      // Kept built underneath (no reloads after unlocking), but hidden and
      // out of reach of taps and screen readers.
      Offstage(offstage: locked, child: child),
      // Its own overlay: this sits above the app's navigator, and the PIN
      // field needs one for its cursor and selection handles.
      if (locked)
        Overlay(initialEntries: [
          OverlayEntry(builder: (_) => const _LockScreen()),
        ]),
    ]);
  }
}

class _LockScreen extends ConsumerStatefulWidget {
  const _LockScreen();

  @override
  ConsumerState<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<_LockScreen> {
  final _field = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    final n = ref.read(hideLockProvider.notifier);
    if (n.unlock(_field.text)) return;
    HapticFeedback.heavyImpact();
    final wait = n.retryIn;
    _field.clear();
    setState(() => _error = wait != null
        ? 'Too many tries. Wait ${wait.inSeconds + 1} s'
        : 'Wrong PIN');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_outline_rounded, size: 40, color: c.primary),
                const SizedBox(height: 16),
                Text('Panel is locked', style: context.text.titleLarge),
                const SizedBox(height: 4),
                Text('Enter your PIN',
                    style: context.text.bodyMedium
                        ?.copyWith(color: c.onSurfaceVariant)),
                const SizedBox(height: 24),
                _pinField(
                    controller: _field,
                    error: _error,
                    onSubmitted: (_) => _submit()),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: _submit, child: const Text('Unlock')),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
