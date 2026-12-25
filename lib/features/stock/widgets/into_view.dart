import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// Scrolls the page back up to what [context] shows, when that has just opened above the edge of
/// the screen. With [heading] it goes on to the start of the section, for something that is still
/// on its way to the top of it.
Future<void> comeIntoView(BuildContext context, {bool heading = false}) async {
  // The sheet that led to it is nearly gone by then.
  await Future<void>.delayed(Motion.quick);
  if (!context.mounted) return;
  RenderObject what = context.findRenderObject()!;
  while (heading && what.parent is RenderBox) {
    what = what.parent!;
  }
  final page = Scrollable.of(context, axis: Axis.vertical).position;
  final top = RenderAbstractViewport.of(what).getOffsetToReveal(what, 0).offset;
  if (top >= page.pixels) return;
  final to = math.max(top, page.minScrollExtent);
  Motion.reduced(context)
      ? page.jumpTo(to)
      : await page.animateTo(to, duration: Motion.base, curve: Motion.out);
}
