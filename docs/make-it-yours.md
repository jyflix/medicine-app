# Make it yours

What to change when you build the app under your own name, or for another country. Each part can be done by
itself. When you are through, run `flutter test test/core/brand_test.dart` and the
[other checks](development.md#check-your-work). You need [permission](../README.md#licence) before you hand out an
app of your own.

- [Name](#name)
- [Identifier](#identifier)
- [Icon and opening](#icon-and-opening)
- [Colours](#colours)
- [The bell](#the-bell)
- [The map](#the-map)
- [One pharmacy, or a store](#one-pharmacy-or-a-store)
- [Languages](#languages)
- [Another country](#another-country)

## Name

The name stands in ten places. A test keeps them equal, so it tells you if you forgot one.

| Where | What |
| --- | --- |
| `lib/core/brand.dart` | `appName`, and `nameSeam`: how far into the name the capsule parts in the opening |
| `android/app/src/main/AndroidManifest.xml` | `android:label` |
| `ios/Runner/Info.plist` | `CFBundleDisplayName`, `CFBundleName`, and the five sentences with which an iPhone asks for the camera, photos, the location and the local network |
| `README.md` | the first line |

The files of a [release](development.md#make-a-release) are called after the app as well. Their names are in
`.github/workflows/release.yml`, `.github/workflows/ci.yml` (`PACKED`), `.github/workflows/google-play.yml`,
`.github/workflows/google-proof.yml`, `tool/release_notes.py`, `tool/pack_server.py`, `server/install.sh` and, for the
film, `tool/media/film_test.dart`. The links at the top of `README.md` lead to these files. Leave the word `upchaar` in
`release.yml` and `google-proof.yml` behind `--ks-key-alias`, and in `google-play.yml` at the end of the line with
`jarsigner`: that is the name of the key that `tool/signing.sh` makes.

The address of this repository also stands in links and in `tool`. `git grep jyflix/upchaar` finds them all.

Before you publish a name, look whether somebody else already uses it for medicines where you are.

The name of the *pharmacy* is something else. It is set in the app, under Manage, Shop settings.

## Identifier

`com.jyflix.pharmacy` has to become something of your own, such as `com.example.pharmacy`, before the app goes
to a store or next to somebody else's version on the same phone:

- `android/app/build.gradle.kts`: `namespace` and `applicationId`
- `MainActivity.kt`, in the folders `com/jyflix/pharmacy` under `android/app/src/main/kotlin`: its first line, and
  the names of these three folders
- `ios/Runner.xcodeproj/project.pbxproj`: `PRODUCT_BUNDLE_IDENTIFIER`, three times for the app and three times
  for its tests. In Xcode that is Runner, "Signing & Capabilities".
- `lib/core/map/map_style.dart`: `userAgent`, with which the app introduces itself to the map server
- `.github/workflows/ci.yml`: three times, where the finished app is started on an Android phone. Without this
  the checks fail, and GitHub makes no release.

## Icon and opening

`tool/icons.py` draws the icon and the first picture for both systems. Change the shapes or colours at its top,
then:

```sh
pip install pillow
python3 tool/icons.py
```

Android 8 and later draw the icon from `android/app/src/main/res/drawable` and `values/colors.xml` instead, so
change those as well. The opening in `lib/app/boot.dart` begins exactly where that first picture ends. If you
change the size, the tilt or the colours, change both: the colours are `green` and `butter` there. On the iPhone
the colour behind the first picture is `backgroundColor` in `ios/Runner/Base.lproj/LaunchScreen.storyboard`.

## Colours

`lib/core/theme/palette.dart` has every colour, for each role in light and dark. A test checks that words stay
readable on all of them. Drawings, charts and the map take their colours from there.

## The bell

`tool/bell.py` makes the sound for new work out of a few numbers, and needs nothing but Python:

```sh
python3 tool/bell.py
```

Android keeps the first sound that a kind of notification was made with. So after a change, rename the channel
`work` in `lib/core/services/alerts.dart`, for example to `work2`, or phones go on with the old one. Change the
word `work` itself, in `enum _Channel` and in `_Channel.work`, not the title "New orders and jobs" below it.
`test/kit/services_test.dart` expects the old word, so change it there too.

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

Give the same settings to `flutter build apk` in `.github/workflows/ci.yml`, which builds the app for the releases, to
`flutter build appbundle` in `tool/google_play.sh`, and to `flutter build ipa` in `tool/iphone.sh`.

## One pharmacy, or a store

Without any settings the app is the demo, and opens with [a page that says who made it](#the-page-in-front-of-the-demo).
These make it the app of your pharmacy, and get it ready for a store. Like those of the map, they are told to the
build, and each of them may be left out:

| Setting | What it does | Without it |
| --- | --- | --- |
| `PHARMACY_SERVER` | The address of your server. A new phone opens there after the first pages, and "Try the demo" leads to the demo | The app is the demo, and connects to no pharmacy |
| `PHARMACY_NAME` | What your pharmacy is called, for people who have not signed in yet | It goes by its address |
| `REVIEW_SERVER` | The address of a second server with the demo pharmacy, for those who [check the app for a store](stores.md#what-the-reviewers-need). Only the phone numbers of the demo sign in there | Nobody can sign in with those numbers |
| `PRIVACY_POLICY` | Your web page about privacy. If the pharmacy has one in its shop settings, that one comes first | The app shows a page of its own |
| `TERMS_OF_USE` | Your web page with the terms of use | The app shows a page of its own |
| `SUPPORT_PAGE` | Your web page with help for the app, which "Help on the web" in the settings opens | There is no such row |
| `STORE` | With `true` the address of the server has to begin with https, also inside the shop | Inside the shop it may begin with `http://` |

```sh
flutter build apk --release \
  --dart-define=PHARMACY_SERVER=https://shop.example.com \
  --dart-define=PHARMACY_NAME='Asha Medicals' \
  --dart-define=PRIVACY_POLICY=https://example.com/privacy \
  --dart-define=TERMS_OF_USE=https://example.com/terms \
  --dart-define=SUPPORT_PAGE=https://example.com/help
```

`flutter build appbundle` and `flutter build ipa` take the same settings, and `--dart-define=STORE=true` as well.

- **An address needs https and a name,** such as `https://shop.example.com`. Only the server may do without while
  it is on your computer or in the same Wi-Fi, such as `http://192.168.1.10:8080`, which is good for
  [trying it](development.md#with-a-server-on-the-same-computer). Any other address counts as left out, so open the
  finished app once and look.
- **A phone that has the app keeps its pharmacy,** also when the next version is built for another one, and one
  that was in the demo opens there again, with a button that leads to the pharmacy. An app with `STORE` always goes
  to the one that it was built for, so an update can bring another address. Whoever was signed in at the old one is
  signed out, and medicine reminders stay silent until they sign in again.
- **The app's own pages** are `lib/features/account/privacy_screen.dart` and
  `lib/features/account/terms_screen.dart`. People rely on every sentence. Whoever changes what is kept, who sees
  it or how long it stays, changes them too.

### The page in front of the demo

"This is a demo made by youcric.in" comes at every start of the demo, with the town by day in the light theme and by
night in the dark one. An app with `PHARMACY_SERVER` or `STORE` never shows it. The page is
`lib/features/welcome/made_by.dart`. The website, the colours and the logo are in `lib/core/art/youcric.dart`, and
belong to [YouCric](https://youcric.in).

To leave the page out, let `saysWhoMadeItProvider` in the first of these files always say `false`. The checks look for
the page, so remove `test/features/made_by_test.dart`, `test/shots/made_by_shots_test.dart` and the first step in
`integration_test/walk.dart` as well, and expect 12 pictures in `test/core/device_walk_test.dart` instead of 13.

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
| Postal code | `lib/features/account/address_edit_screen.dart`: the field "PIN code" and `_checkPincode` only take the six digits of India. Without a change nobody elsewhere can save an address, and so nobody can order a delivery |
| Tax | the rates to choose from are in `lib/features/stock/widgets/product_terms.dart`, and what stands on the invoice in `lib/core/services/invoice.dart` |
| Paying by phone | `lib/core/services/upi_qr.dart` makes the UPI code. Without a UPI ID in the shop settings it never shows |
| Brand names of medicines | `packages/pharmacy_core/lib/src/names.dart` |
| The number plate on a rider's page, with "IND" in its corner | `lib/features/ride/widgets/vehicle_card.dart` |
| The demo pharmacy | `packages/pharmacy_core/lib/src/seed`: products, people, places and 45 days of history |
| Mobile numbers | people sign in and sign up with the ten digits of an Indian number, behind a fixed +91: `MobileField` in `lib/core/widgets/fields.dart`. The server and all other fields take numbers from everywhere, with 8 to 15 digits. WhatsApp needs the country code: `_international` in `lib/core/services/launch.dart` puts 91 in front of ten digits without one |
