import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy/core/charts/stat_tile.dart';
import 'package:pharmacy/core/theme/app_theme.dart';
import 'package:pharmacy/core/widgets/whole_words.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../support/shots.dart';
import '../support/words.dart';

void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester tester, Widget child, {double text = 1}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Role.customer, Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(size: phone, textScaler: TextScaler.linear(text)),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  group('whole words', () {
    const name = 'Lakshmi Subramaniam';
    const style = TextStyle(fontSize: 20, height: 1.3);

    /// The name in [width], and how large its letters are as a share of what they should be.
    Future<double> shrunk(WidgetTester tester, double width) async {
      await show(
        tester,
        SizedBox(
          width: width,
          child: const Align(
            heightFactor: 1,
            child: WholeWords(child: Text(name, style: style)),
          ),
        ),
      );
      final words = tester.renderObject<RenderBox>(find.byType(WholeWords));
      expect(words.size.width, lessThanOrEqualTo(width));
      expect(words.getDryLayout(words.constraints), words.size);
      expect(words.getMaxIntrinsicHeight(width), moreOrLessEquals(words.size.height));
      return tester.getRect(find.text(name)).height / tester.getSize(find.text(name)).height;
    }

    testWidgets('stay as they are where they fit', (tester) async {
      expect(await shrunk(tester, 340), 1);
      expect(tester.getSize(find.byType(WholeWords)).height, 26, reason: 'one line');
      expect(await shrunk(tester, 150), 1);
      expect(tester.getSize(find.byType(WholeWords)).height, 52, reason: 'two lines');
      expect(tornWords(tester, find.text(name)), isEmpty);
    });

    testWidgets('get a little smaller rather than leaving one alone below', (tester) async {
      await shrunk(tester, 340);
      final line = tester.renderObject<RenderBox>(find.text(name)).getMaxIntrinsicWidth(9999);
      expect(await shrunk(tester, line * 0.92), moreOrLessEquals(0.92, epsilon: 0.01));
      expect(tester.getSize(find.byType(WholeWords)).height, lessThan(26), reason: 'one line');
      expect(await shrunk(tester, line * 0.8), 1);
      expect(tester.getSize(find.byType(WholeWords)).height, 52, reason: 'two lines');
    });

    testWidgets('get smaller together where the longest has too little room', (tester) async {
      await shrunk(tester, 340);
      final word = tester.renderObject<RenderBox>(find.text(name)).getMinIntrinsicWidth(9999);
      final share = await shrunk(tester, word * 0.8);
      expect(share, moreOrLessEquals(0.8, epsilon: 0.01));
      expect(tornWords(tester, find.text(name)), isEmpty);
      expect(tester.getSize(find.byType(WholeWords)).height, moreOrLessEquals(52 * share));
    });

    testWidgets('are never too small to read', (tester) async {
      expect(await shrunk(tester, 40), moreOrLessEquals(0.65));
      expect(tornWords(tester, find.text(name)), isNotEmpty);
    });

    testWidgets('stand on the line of their neighbours and can be touched', (tester) async {
      var touched = 0;
      const beside = Key('beside');
      await show(
        tester,
        SizedBox(
          width: 130,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text('by', key: beside, style: style),
              const SizedBox(width: 10),
              Expanded(
                child: WholeWords(
                  child: GestureDetector(
                    onTap: () => touched++,
                    child: const Text('Subramaniam', style: style),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final words = tester.getRect(find.text('Subramaniam'));
      final scale = words.height / tester.getSize(find.text('Subramaniam')).height;
      expect(scale, inExclusiveRange(0.65, 1));
      double foot(Finder text) => tester
          .renderObject<RenderParagraph>(text)
          .getDryBaseline(const BoxConstraints(), TextBaseline.alphabetic)!;
      final line = tester.getRect(find.byKey(beside)).top + foot(find.text('by'));
      expect(words.top + foot(find.text('Subramaniam')) * scale, moreOrLessEquals(line));
      await tester.tapAt(words.bottomRight - const Offset(3, 3));
      expect(touched, 1);
    });

    testWidgets('fit into tiles that share their height', (tester) async {
      await show(
        tester,
        text: 2,
        const SizedBox(
          width: 320,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatTile(label: 'Answered', value: '1', icon: Icons.forum_rounded),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: StatTile(label: 'Solved', value: '0', icon: Icons.check_circle_rounded),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tornWords(tester, find.byType(StatTile)), isEmpty);
      final tiles = find.byType(StatTile);
      expect(tester.getSize(tiles.first).height, tester.getSize(tiles.last).height);
      expect(tester.takeException(), isNull);
    });
  });
}
