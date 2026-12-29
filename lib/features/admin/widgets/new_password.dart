import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/format.dart';
import '../../../core/kit.dart';
import '../../../core/state/reads.dart';

// Passwords that somebody hands over: making one up, showing it in large letters, and setting it
// for a person who has lost theirs.

/// Short everyday words that sound like nothing else and are spelled the way they sound,
/// because they are read out over a counter or a bad line.
final _words =
    ('apple banana basket bench blanket bottle bridge brush bucket butter button cactus camel '
            'candle canvas carpet carrot castle cherry clock cloud coconut copper corner cotton '
            'cricket curtain dancer diamond dinner dolphin donkey dragon drum eagle elephant engine '
            'feather finger flag forest garden garlic ginger giraffe golden guitar hammer honey '
            'island jacket jasmine jungle kettle kitchen ladder lamp lemon lion lotus mango marble '
            'market melon mirror monkey moon mountain museum needle ocean orange paper parrot peacock '
            'pencil pepper pillow planet pocket potato pumpkin rabbit rainbow ribbon river rocket '
            'saffron sandal silver sparrow spider spoon stone summer sunset table temple tiger tomato '
            'tower train tunnel turtle umbrella velvet village violin walnut window winter yellow '
            'zebra')
        .split(' ');

/// Three words and a number: easy to read out, easy to type, hard to guess.
String suggestPassword([Random? random]) {
  final dice = random ?? Random.secure();
  final words = <String>{};
  while (words.length < 3) {
    words.add(_words[dice.nextInt(_words.length)]);
  }
  return [...words, dice.nextInt(90) + 10].join('-');
}

/// A password large enough to read out, with a way to get another one while it can still be
/// changed.
class PasswordWords extends StatelessWidget {
  const PasswordWords(this.password, {super.key, this.onAnother});

  final String password;
  final VoidCallback? onAnother;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, style = numberStyle(24, weight: FontWeight.w700, color: pal.onSoft);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: pal.soft,
        shape: const RoundedRectangleBorder(borderRadius: Corner.large),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
        child: Row(
          spacing: Gap.s,
          children: [
            Expanded(
              child: Semantics(
                label: 'Password: ${password.replaceAll('-', ', dash, ')}',
                excludeSemantics: true,
                child: Swap(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    key: ValueKey(password),
                    // As high as the button beside it, so nothing moves when that is gone.
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      heightFactor: 1,
                      child: context.roomy
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(password, maxLines: 1, style: style),
                            )
                          // Breaks after a dash, never inside a word.
                          : Text(
                              password.replaceAll('-', '-\u200B'),
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.4),
                              style: style,
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (onAnother != null)
              RoundButton(icon: Icons.refresh_rounded, label: 'Another password', onTap: onAnother),
          ],
        ),
      ),
    );
  }
}

/// Gives somebody a new password. It is shown until the sheet is closed and never again.
Future<void> showPasswordReset(BuildContext context, AppUser user) =>
    showAppSheet<void>(context, title: 'New password', builder: (context) => _Reset(user));

class _Reset extends ConsumerStatefulWidget {
  const _Reset(this.user);

  final AppUser user;

  @override
  ConsumerState<_Reset> createState() => _ResetState();
}

class _ResetState extends ConsumerState<_Reset> {
  String _password = suggestPassword();
  bool _set = false;

  Future<void> _save() async {
    await ref.read(apiProvider).resetPassword(widget.user.id, _password);
    if (mounted) setState(() => _set = true);
  }

  void _share() {
    final shop = ref.read(shopProvider).name, user = widget.user;
    Share.text(
      context,
      'Your new password for $shop is $_password\n\n'
      'Sign in with ${phoneLabel(user.phone)}, then change it in your account.',
      subject: 'Your new password for $shop',
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Swap(
          alignment: AlignmentDirectional.topStart,
          child: Text(
            _set ? 'You will not see it again' : 'The old one will stop working',
            key: ValueKey(_set),
            style: context.text.bodySmall,
          ),
        ),
        const SizedBox(height: Gap.l),
        PasswordWords(
          _password,
          onAnother: _set ? null : () => setState(() => _password = suggestPassword()),
        ),
        const SizedBox(height: Gap.xl),
        if (_set) ...[
          CapsuleButton(
            key: const ValueKey('share'),
            label: 'Share',
            icon: Icons.ios_share_rounded,
            onPressed: _share,
          ),
          const SizedBox(height: 10),
          CapsuleButton(
            key: const ValueKey('done'),
            label: 'Done',
            tone: ButtonTone.soft,
            onPressed: () => Navigator.pop(context),
          ),
        ] else
          CapsuleButton(key: const ValueKey('set'), label: 'Set password', onPressed: _save),
      ],
    );
  }
}
