# Make it yours

What to change when you build the app under your own name, or for another country. Each part can be done by
itself. When you are through, run `flutter test test/core/brand_test.dart` and the
[other checks](development.md#check-your-work).

- [Name](#name)
- [Identifier](#identifier)
- [Icon and opening](#icon-and-opening)
- [Colours](#colours)
- [The bell](#the-bell)
- [The map](#the-map)
- [Languages](#languages)
- [Another country](#another-country)

## Name

The name stands in five places. A test keeps them equal, so it tells you if you forgot one.

| Where | What |
| --- | --- |
| `lib/core/brand.dart` | `appName`, and `nameSeam`: how far into the name the capsule parts in the opening |
| `android/app/src/main/AndroidManifest.xml` | `android:label` |
| `ios/Runner/Info.plist` | `CFBundleDisplayName` and `CFBundleName` |
| `README.md` | the first line |

The files of a [release](development.md#make-a-release) are called after the app as well. Their names are in
`.github/workflows/release.yml`, `tool/release_notes.py` and `tool/pack_server.py`.

Before you publish a name, look whether somebody else already uses it for medicines where you are.

The name of the *pharmacy* is something else. It is set in the app, under Manage, Shop settings.

## Identifier

`com.jyflix.pharmacy` has to become something of your own, such as `com.example.pharmacy`, before the app goes
to a store or next to somebody else's version on the same phone:

- `android/app/build.gradle.kts`: `namespace` and `applicationId`
- `android/app/src/main/kotlin/com/jyflix/pharmacy/MainActivity.kt`: the first line, and the folders it is in
- `ios/Runner.xcodeproj/project.pbxproj`: `PRODUCT_BUNDLE_IDENTIFIER`, three times for the app and three times
  for its tests. In Xcode that is Runner, "Signing & Capabilities".
- `lib/core/map/map_style.dart`: `userAgent`, with which the app introduces itself to the map server

## Icon and opening

`tool/icons.py` draws the icon and the first picture for both systems. Change the shapes or colours at its top,
then:

```sh
pip install pillow
python3 tool/icons.py
```

Android 8 and later draw the icon from `android/app/src/main/res/drawable` and `values/colors.xml` instead, so
change those as well. The opening in `lib/app/boot.dart` begins exactly where that first picture ends. If you
change the size or the tilt, change both.

## Colours

`lib/core/theme/palette.dart` has every colour, for each role in light and dark. A test checks that words stay
readable on all of them. Drawings, charts and the map take their colours from there.

## The bell

`tool/bell.py` makes the sound for new work out of a few numbers, and needs nothing but Python:

```sh
python3 tool/bell.py
```

Android keeps the first sound that a kind of notification was made with. So give the channel `work` in
`lib/core/services/alerts.dart` a new name after a change, or phones go on with the old one.

## The map

The streets come from OpenStreetMap. Its servers are run by volunteers and make no promise to shops. A busy shop
should use a paid map service with tiles in the same form, and name it on the map as the service asks:

```sh
flutter build apk --release \
  --dart-define=MAP_TILES='https://tiles.example.com/{z}/{x}/{y}.png?key=…' \
  --dart-define=MAP_CREDIT='© Example, © OpenStreetMap contributors' \
  --dart-define=MAP_LICENCE='https://example.com/copyright'
```

With an empty `MAP_TILES` the app never loads any streets and draws a simple map itself.

## Languages

The words of the app are in English, in the code of each screen. They are not collected in one file yet, so
translating the whole app is a bigger job. Two things already speak other languages:

- **Doses,** in Hindi, Kannada, Tamil and Telugu, for somebody in the family who reads one of them better:
  `lib/core/dose_languages.dart`. Only add what somebody has read who speaks the language and knows medicines.
- **The search,** which understands everyday words in Hindi, Marathi, Kannada, Tamil, Telugu, Malayalam and
  Bengali: `packages/pharmacy_core/lib/src/names.dart`.

## Another country

| What | Where |
| --- | --- |
| Emergency number 112 | `lib/features/account/help_screen.dart`, `lib/features/ride/widgets/rider_help.dart`, `packages/pharmacy_core/lib/src/names.dart` (what the search answers, with a second number for people who need somebody to talk to), `lib/features/support/chats.dart` (makes "call 112" in a chat something to tap) |
| Currency | in the app: Manage, Shop settings, Currency and rounding. Only the sign changes, and nothing is converted |
| Which medicines need a prescription, and which never leave with a rider | `Schedule` in `packages/pharmacy_core/lib/src/enums.dart`, with the drug schedules of India |
| Tax | the rates to choose from are in `lib/features/stock/widgets/product_terms.dart`, and what stands on the invoice in `lib/core/services/invoice.dart` |
| Paying by phone | `lib/core/services/upi_qr.dart` makes the UPI code. Without a UPI ID in the shop settings it never shows |
| Brand names of medicines | `packages/pharmacy_core/lib/src/names.dart` |
| The number plate on a rider's page, with "IND" in its corner | `lib/features/ride/widgets/vehicle_card.dart` |
| The demo pharmacy | `packages/pharmacy_core/lib/src/seed`: products, people, places and 45 days of history |
| Phone numbers | nothing to do. The app takes numbers from everywhere, with 8 to 15 digits |
