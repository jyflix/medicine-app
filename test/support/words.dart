import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Words inside [where] that go on in the next line, "Paracetam" above "ol".
Set<String> tornWords(WidgetTester tester, Finder where) => {
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: where, matching: find.byType(RichText)),
  ))
    for (final word in RegExp(r'[^\s/-]+').allMatches(text.text.toPlainText()))
      if ({
            for (final box in text.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
              boxHeightStyle: BoxHeightStyle.max,
            ))
              box.top.round(),
          }.length >
          1)
        word[0]!,
};
