import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../app/backends.dart';
import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/settings.dart';
import 'opening_shop.dart';
import 'role_switch.dart';
import 'sign_out.dart';

/// Where to go: a pharmacy that answered, or null for the demo.
typedef _Move = ({Pharmacy? to});

/// Lets people move the app to their own pharmacy's server, and back to the demo. Offer it only
/// where [Backends.canConnect].
Future<void> openConnectSheet(BuildContext context, WidgetRef ref) async {
  final isDemo = ref.read(settingsProvider).server.isEmpty;
  final move = await showAppSheet<_Move>(
    context,
    title: isDemo ? 'Connect to your pharmacy' : 'Your pharmacy',
    builder: (_) => const _ConnectSheet(),
  );
  if (move != null && context.mounted) await moveTo(context, ref, move.to);
}

class _ConnectSheet extends ConsumerStatefulWidget {
  const _ConnectSheet();

  @override
  ConsumerState<_ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends ConsumerState<_ConnectSheet> {
  final _address = TextEditingController();
  late bool _asking = ref.read(settingsProvider).server.isEmpty;

  /// The pharmacy that answered at the address that is typed now.
  Pharmacy? _found;
  String? _fault;
  bool _looking = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _typed(String _) {
    if (_found != null || _fault != null) {
      setState(() {
        _found = null;
        _fault = null;
      });
    }
  }

  Future<void> _find() async {
    if (_looking) return;
    final typed = _address.text;
    setState(() {
      _looking = true;
      // The same words twice in a row would not shake the field again.
      _fault = null;
    });
    Pharmacy? found;
    String? why;
    try {
      found = await ref.read(backendsProvider).find(typed);
    } on AppFault catch (fault) {
      why = fault.message;
    }
    if (!mounted) return;
    // An answer about an address that has changed in the meantime means nothing.
    final counts = _address.text == typed;
    if (counts && found != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      Haptics.success();
    }
    setState(() {
      _looking = false;
      if (!counts) return;
      _found = found;
      _fault = why;
    });
  }

  void _go(Pharmacy? to) => Navigator.pop<_Move>(context, (to: to));

  @override
  Widget build(BuildContext context) {
    final AppSettings(:server, :serverName) = ref.watch(settingsProvider);
    final edition = ref.watch(editionProvider);
    final quiet = context.text.bodyMedium!.copyWith(color: context.pal.muted);
    if (!_asking) {
      // Where the app opens at a pharmacy, few people have ever seen the demo.
      final knowsDemo = edition.server.isEmpty;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: OpeningShop(name: serverName, height: 180)),
          const SizedBox(height: Gap.l),
          Text('You are connected to $serverName.', style: context.text.titleMedium),
          const SizedBox(height: 2),
          Text(Uri.tryParse(server)?.authority ?? server, style: quiet),
          const SizedBox(height: Gap.m),
          Text(
            [
              knowsDemo
                  ? 'Going back signs you out here. The demo is still on this phone, the way you '
                        'left it.'
                  : 'The demo is a made-up pharmacy on this phone. Going there signs you out here.',
              ?silencedReminders(ref),
            ].join(' '),
            style: quiet,
          ),
          const SizedBox(height: Gap.xl),
          CapsuleButton(
            label: knowsDemo ? 'Go back to the demo' : 'Go to the demo',
            onPressed: () => _go(null),
          ),
          const SizedBox(height: 10),
          CapsuleButton(
            label: 'Connect to another pharmacy',
            tone: ButtonTone.soft,
            // Very large words need all the room there is.
            small: !context.roomy,
            onPressed: () => setState(() => _asking = true),
          ),
        ],
      );
    }
    final found = _found;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Unfold(
          child: found == null
              ? null
              : Padding(
                  key: ValueKey(found),
                  padding: const EdgeInsets.only(bottom: Gap.l),
                  child: Center(child: OpeningShop(name: found.name, height: 180)),
                ),
        ),
        Swap(
          alignment: Alignment.topLeft,
          child: Text(
            key: ValueKey((found, _looking)),
            _looking
                ? 'Looking for it. This can take a few seconds.'
                : found == null
                ? 'If your pharmacy runs its own server, ask for its address and type it here.'
                : '${found.name} answered. The demo stays on this phone for later.',
            style: quiet,
          ),
        ),
        const SizedBox(height: Gap.l),
        AppField(
          label: 'Address',
          hint: 'shop.example.com',
          // On the shop's own Wi-Fi there is hardly ever https, and a store build needs that.
          helper: found == null && !edition.forStore
              ? 'On its own Wi-Fi it can be numbers, like 192.168.1.10:8080'
              : null,
          icon: Icons.storefront_rounded,
          controller: _address,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.search,
          autofocus: true,
          onChanged: _typed,
          onSubmitted: (_) => unawaited(_find()),
          error: _fault,
        ),
        const SizedBox(height: Gap.xl),
        CapsuleButton(
          label: found == null ? 'Find the pharmacy' : 'Connect to ${found.name}',
          celebrate: false,
          onPressed: found == null ? _find : () => _go(found),
        ),
      ],
    );
  }
}
