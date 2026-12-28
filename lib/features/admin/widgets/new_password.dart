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
    final pal = context.pal;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: pal.soft,
        shape: const RoundedRectangleBorder(borderRadius: Corner.large),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Password: ${password.replaceAll('-', ', dash, ')}',
                excludeSemantics: true,
                child: Swap(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    // Breaks after a dash, never inside a word.
                    password.replaceAll('-', '-\u200B'),
                    key: ValueKey(password),
                    // Large as it is, it only grows until its longest word fills a small phone.
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                    style: numberStyle(24, weight: FontWeight.w700, color: pal.onSoft),
                  ),
                ),
              ),
            ),
            if (onAnother != null)
              RoundButton(
                icon: Icons.refresh_rounded,
                label: 'Suggest another one',
                onTap: onAnother,
              ),
          ],
        ),
      ),
    );
  }
}

/// Gives somebody a new password. It is shown until the sheet is closed and never again.
Future<void> showPasswordReset(BuildContext context, AppUser user) => showAppSheet<void>(
  context,
  title: 'New password for ${user.firstName}',
  builder: (context) => _Reset(user),
);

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
      'Sign in with your mobile number ${phoneLabel(user.phone)}, then choose a password of '
      'your own on your account page.',
      subject: 'Your new password for $shop',
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final who = widget.user.firstName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Swap(
          alignment: AlignmentDirectional.topStart,
          child: Text(
            _set
                ? 'It works from now on. Read it out to $who or share it: once this is closed, '
                      'nobody can look it up again.'
                : 'The old password stops working as soon as you set this one.',
            key: ValueKey(_set),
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
            label: 'Share with $who',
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
          CapsuleButton(key: const ValueKey('set'), label: 'Set this password', onPressed: _save),
      ],
    );
  }
}
