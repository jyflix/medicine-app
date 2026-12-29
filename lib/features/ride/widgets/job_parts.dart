import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../../core/kit.dart';
import '../../../core/state/reads.dart';
import '../../common/order_parts.dart';
import '../rides.dart';
import 'figure_row.dart';
import 'job_stage.dart';

// What the steps of a delivery share: the map, the title, the place to go to and the ways to reach
// whoever is there.

/// The map of a job, behind the sheet of a [JobStage].
class JobMap extends StatelessWidget {
  const JobMap({super.key, required this.order, required this.shop, this.riding = false});

  final Order order;
  final GeoPoint shop;

  /// Whether the map follows the scooter. Otherwise it shows the whole way.
  final bool riding;

  @override
  Widget build(BuildContext context) => LiveMap(
    shop: shop,
    home: order.address?.at,
    path: order.path,
    rider: riding ? order.riderAt : null,
    heading: order.riderHeading,
    follow: riding,
    padding: JobStage.covered(context),
  );
}

/// Page margins for a part of a step.
class JobInset extends StatelessWidget {
  const JobInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: pageInset(MediaQuery.sizeOf(context).width)),
    child: child,
  );
}

/// The one thing to do now, in large words. A long name makes them smaller, so that they always
/// stay on one line.
class StepTitle extends StatelessWidget {
  const StepTitle(this.words, {super.key, this.place});

  final String words;

  /// "Stop 1 of 2". Null for somebody with a single bag.
  final String? place;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (place case final place?)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.s),
          child: Tag(place),
        ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Semantics(header: true, child: Text(words, style: context.text.displaySmall)),
      ),
    ],
  );
}

/// Where to go: the street or the name of the house in large letters, and the rest of the address
/// below.
class Place extends StatelessWidget {
  const Place({super.key, required this.name, this.lines = const [], this.landmark = ''});

  final String name;
  final List<String> lines;

  /// What to look out for. Many houses in India are easier to find by it than by their number.
  final String landmark;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Headline(name, style: context.text.headlineSmall!),
      for (final line in lines)
        if (line.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(line, style: context.text.bodyLarge),
          ),
      if (landmark.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Icon(Icons.flag_rounded, size: 20, color: context.pal.primaryText),
              const SizedBox(width: 6),
              Expanded(child: Text(landmark, style: context.text.bodyLarge)),
            ],
          ),
        ),
    ],
  );
}

/// The ways to a place and to whoever is there, side by side: round buttons, large enough for a
/// glove, with their names below.
class JobActions extends ConsumerWidget {
  const JobActions({
    super.key,
    required this.order,
    required this.who,
    required this.phone,
    required this.onNavigate,
    this.onStreetView,
  });

  final Order order;

  /// Who picks up the phone.
  final String who, phone;
  final VoidCallback onNavigate;
  final VoidCallback? onStreetView;

  /// How wide "Street view" is in its usual size, with some air around it.
  static const _longest = 80.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ways = [
      _Way(Icons.navigation_rounded, 'Navigate', main: true, onTap: onNavigate),
      if (onStreetView case final look?) _Way(Icons.streetview_rounded, 'Street view', onTap: look),
      if (phone.isNotEmpty)
        _Way(
          Icons.call_rounded,
          'Call',
          aloud: 'Call $who',
          onTap: () => Launch.call(context, phone).ignore(),
        ),
      if (order.hasAccount)
        _Way(
          Icons.chat_bubble_rounded,
          'Chat',
          aloud: 'Chat about ${order.number}',
          unread: ref.unreadIn(order),
          onTap: () => openOrderChat(context, ref, order.id).ignore(),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final cell = box.maxWidth / (context.roomy ? ways.length : 2);
        return MediaQuery.withClampedTextScaling(
          // The names stand side by side, so they grow no further than the longest one can.
          maxScaleFactor: math.max(1, cell / _longest),
          child: Wrap(
            runSpacing: Gap.l,
            children: [for (final way in ways) SizedBox(width: cell, child: way)],
          ),
        );
      },
    );
  }
}

/// One of the [JobActions].
class _Way extends StatelessWidget {
  const _Way(
    this.icon,
    this.name, {
    this.aloud,
    this.main = false,
    this.unread = 0,
    required this.onTap,
  });

  final IconData icon;
  final String name;

  /// What a screen reader says instead of [name].
  final String? aloud;

  /// The one that is used on every trip.
  final bool main;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = context.pal, words = aloud ?? name;
    return Center(
      child: Pressable(
        onTap: onTap,
        depth: 0.9,
        shape: const RoundedRectangleBorder(borderRadius: Corner.small),
        label: unread > 0 ? '$words, $unread new' : words,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconWell(
                  icon,
                  size: 58,
                  color: main ? pal.primary : null,
                  ink: main ? pal.onPrimary : null,
                ),
                if (unread > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Tag('$unread', color: pal.accent, ink: pal.onAccent),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              name,
              textAlign: TextAlign.center,
              style: context.text.labelMedium!.copyWith(color: pal.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Calling and writing, for a step where nobody has to find the way any more.
class Reach extends ConsumerWidget {
  const Reach({super.key, required this.order, required this.who, required this.phone});

  final Order order;
  final String who, phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.unreadIn(order);
    final ways = [
      if (phone.isNotEmpty)
        CapsuleButton(
          label: 'Call',
          icon: Icons.call_rounded,
          tone: ButtonTone.soft,
          onPressed: () => Launch.call(context, phone).ignore(),
        ),
      if (order.hasAccount)
        CapsuleButton(
          label: 'Chat',
          icon: Icons.chat_bubble_rounded,
          tone: ButtonTone.soft,
          trailing: unread > 0 ? '$unread' : null,
          onPressed: () => openOrderChat(context, ref, order.id).ignore(),
        ),
    ];
    return context.roomy
        ? Row(
            spacing: Gap.m,
            children: [for (final way in ways) Expanded(child: way)],
          )
        : Column(spacing: Gap.s, children: ways);
  }
}

extension on WidgetRef {
  /// Messages about [order] that its rider has not seen.
  int unreadIn(Order order) {
    final me = watch(sessionProvider.select((s) => s?.userId));
    return me == null ? 0 : watch(jobChatProvider(order.id))?.unreadFor(me) ?? 0;
  }
}

/// What the customer wants the rider to know, in one calm card.
class NoteCard extends StatelessWidget {
  const NoteCard(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) {
    final ink = context.pal.onSoft;
    return Panel(
      color: context.pal.soft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.sticky_note_2_rounded, size: 24, color: ink),
          const SizedBox(width: Gap.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Note', style: context.text.titleMedium!.copyWith(color: ink)),
                const SizedBox(height: 2),
                Text(words, style: context.text.bodyLarge!.copyWith(color: ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the way to the door in the phone's own maps app.
void directionsTo(BuildContext context, Order order) {
  final to = order.address;
  if (to == null) return;
  Launch.directions(
    context,
    to.at,
    name: order.customer.name,
    address: to.oneLine,
    twoWheeler: true,
  ).ignore();
}

/// The address of the pharmacy for somebody on the way there.
extension ShopAddress on ShopSettings {
  /// On two lines, broken at the comma next to its middle. The PIN code is for letters.
  List<String> get addressLines {
    final address = addressLine.trim().replaceFirst(RegExp(r'[\s,-]*\d{3} ?\d{3}$'), '');
    final commas = [for (final m in ','.allMatches(address)) m.start];
    if (commas.isEmpty) return [address];
    final middle = address.length / 2;
    final cut = commas.reduce((a, b) => (b - middle).abs() < (a - middle).abs() ? b : a);
    return [address.substring(0, cut), address.substring(cut + 1).trim()];
  }
}

/// Opens the way to the pharmacy there.
void directionsToShop(BuildContext context, ShopSettings shop) => Launch.directions(
  context,
  shop.at,
  name: shop.name,
  address: shop.addressLine,
  twoWheeler: true,
).ignore();
