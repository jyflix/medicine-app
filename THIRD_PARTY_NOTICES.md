# What belongs to others

This project is made with the work of many people. The app shows the full licence texts under About, "Licences",
and the server comes with them in `licences.txt`. This list names the parts and what they ask for.

## In the app

- **[Flutter](https://flutter.dev)** and the Dart packages in [`pubspec.yaml`](pubspec.yaml), with the ones they
  need. They are under BSD, MIT or Apache 2.0 licences, except `dbus`, `geoclue` and `gsettings` under the
  [Mozilla Public License 2.0](https://www.mozilla.org/MPL/2.0/). These three are for Linux desktops: the app lists
  them, but none of their code is in it.
- **[Lexend](https://github.com/googlefonts/lexend).** Copyright 2018 The Lexend Project Authors, with Reserved
  Font Name "RevReading Lexend". [SIL Open Font License 1.1](assets/licenses/lexend_ofl.txt).
- **[Atkinson Hyperlegible Next](https://github.com/googlefonts/atkinson-hyperlegible-next).** Copyright 2020-2024
  The Atkinson Hyperlegible Next Project Authors. [SIL Open Font License 1.1](assets/licenses/atkinson_ofl.txt).
- **[Outfit](https://github.com/Outfitio/Outfit-Fonts).** Copyright 2021 The Outfit Project Authors.
  [SIL Open Font License 1.1](assets/licenses/outfit_ofl.txt). Cut down to the letters of English, in two weights.
- **The name, the colours and the logo of [YouCric](https://youcric.in)** belong to YouCric. They are on the page that
  says who made the demo.
- **[Material Icons](https://github.com/google/material-design-icons)** by Google, as they come with Flutter, under
  [Creative Commons Attribution 4.0](https://creativecommons.org/licenses/by/4.0/). Cut down to the icons in use.
- **Map data** © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), under the
  [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/): the streets on the map, and the roads
  of the demo in `packages/pharmacy_core/lib/src/seed/demo_people.dart`. Those were worked out with
  [OSRM](https://project-osrm.org).
- **Picture decoders** in the Dart package `image`: OpenEXR, copyright 2002-2011 Industrial Light & Magic, a
  division of Lucasfilm Entertainment Company Ltd.; PvrTcCompressor, copyright 2014 Jeffrey Lim; QuickPVR, copyright
  2010 Limbic Software, Inc.; libwebp, copyright 2010 Google Inc. All under BSD licences. And jpgjs, copyright 2011
  notmasteryet; Apache Batik, copyright 1999-2007 The Apache Software Foundation. Both under the Apache License 2.0.
- **Zooming with a mouse wheel** in the Dart package `flutter_map`: MapLibre GL JS, copyright 2023 MapLibre
  contributors and 2020 Mapbox, under the BSD 3-Clause licence; unitbezier, copyright 2008 Apple Inc., under the BSD
  2-Clause licence.

## In the app for Android

- **AndroidX, Kotlin, kotlinx.coroutines, JetBrains annotations, Gson, Tink, Error Prone annotations, Guava
  ListenableFuture, ReLinker, JSR 305 annotations** and **JSpecify**, under the
  [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0).
- **[desugar_jdk_libs](https://github.com/google/desugar_jdk_libs)**, parts of Java for older phones. Copyright Oracle
  and others, under the GNU General Public License 2.0 with the Classpath Exception.
- **Google Play services** for the location. They are not open source and come under the
  [Android Software Development Kit License](https://developer.android.com/studio/terms).

[`licenses/more.txt`](licenses/more.txt) has the texts for everything that is not a Dart package, and the notices of
Google Play services for the parts inside of them.

## In the server

- The **[Dart](https://dart.dev)** runtime, with BoringSSL, double-conversion, fiat-crypto, ICU, Perfetto and zlib.
- The Dart packages async, characters, collection, crypto, http_parser, meta, path, shelf, source_span, stack_trace,
  stream_channel, string_scanner, term_glyph and typed_data. Copyright the Dart project authors, BSD 3-Clause.
- The **roads of the demo**, map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) under
  the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/), as in the app.
