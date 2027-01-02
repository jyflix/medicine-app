# Development

- [Set up your computer](#set-up-your-computer)
- [Run it](#run-it)
- [Check your work](#check-your-work)
- [Where the tests are](#where-the-tests-are)
- [Pictures and films](#pictures-and-films)
- [Make a release](#make-a-release)
- [Newer versions](#newer-versions)
- [What the names mean](#what-the-names-mean)

How the app is built is on a page of its own: [Architecture](architecture.md).

## Set up your computer

| For | You need |
| --- | --- |
| Everything | [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later. The checks use 3.50.4, which has Dart 3.14 in it. `flutter doctor` says what is missing |
| Android | the Android SDK with API 37 and Java 17 or later, both of which come with Android Studio, and 8 GB of free memory while it builds |
| iPhone | a Mac with Xcode |
| Only the rules and the server | [Dart](https://dart.dev/get-dart) 3.14, nothing else |
| Pictures and films | [ffmpeg](https://ffmpeg.org) |
| The icons and the small tools in `tool/` | Python 3, and Pillow for the icons |

```sh
git clone https://github.com/jyflix/upchaar.git
cd upchaar
flutter pub get
```

## Run it

```sh
flutter run
```

This needs something to run on: a phone with [USB debugging](https://developer.android.com/studio/debug/dev-options),
an Android emulator, or on a Mac an iPhone simulator. `flutter devices` lists what it finds. There is no version
for the web or for desktops.

The demo starts with the same story every day. "Reset demo" on the account page brings the first day back. The page
that says who made the demo comes first, at every start.

### With a server on the same computer

```sh
cd server
dart pub get
dart run bin/server.dart --demo
```

Then start the app in another terminal, with the address of the server as the phone sees it:

```sh
flutter run --dart-define=PHARMACY_SERVER=http://10.0.2.2:8080
```

| The app runs on | Address |
| --- | --- |
| an Android emulator | `http://10.0.2.2:8080` |
| an iPhone simulator | `http://localhost:8080` |
| a phone in the same Wi-Fi | the address of your computer, such as `http://192.168.1.10:8080` |

If it has run as the demo there before, it opens as the demo again. A button below the five roles leads to the
server.

The numbers are `55500 00001` for a customer, then `00002` shopkeeper, `00003` rider, `00004` admin and `00005`
support, and the password is always `demo123`. Unlike on the phone, nobody is played for you here. To start
again, stop the server and delete the folder `server/data/demo`.

## Check your work

These are the checks that GitHub runs for every change:

```sh
flutter pub get
(cd packages/pharmacy_core && dart pub get)
(cd server && dart pub get)

dart format .
dart analyze --fatal-infos lib test integration_test test_driver tool packages/pharmacy_core server
python3 tool/check_docs.py
(cd packages/pharmacy_core && dart test)
(cd server && dart test)
flutter test
```

The first three lines fetch the packages. You need them once, and again when the packages change. Without them
`dart format` does not know how wide the lines are here (100 letters), and the analysis finds thousands of
mistakes that are none.

All of it takes about 25 minutes on a computer with four cores. After a small change, the part you touched is
enough:

```sh
flutter test test/features/ride_test.dart
flutter test test/kit --plain-name "swipe"
(cd packages/pharmacy_core && dart test test/refunds_test.dart)
```

And this is an order in the real app, from the basket to the packed bag, and then a look at the pages of everybody
else. It needs a phone or simulator that is connected:

```sh
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/one_order_test.dart
```

## Where the tests are

| Where | What |
| --- | --- |
| `packages/pharmacy_core/test` | the rules: every command, who may do it, who sees what, money to the paisa. `attack_*` tries what a dishonest app could send, and `orders_random_test.dart` plays thousands of random steps |
| `server/test` | the journal on the disk, power cuts, limits, sign-in, the live link |
| `test/features` | whole screens with the real rules behind them, one file for each area |
| `test/kit` | the pieces that screens are made of: buttons, fields, charts, the map, bills |
| `test/core` | the opening, tabs, notices, the bell |
| `test/remote` | the link to a server, with a pretend one that loses answers and connections, and with the real one |
| `test/shots` | draw every screen, light and dark, with large letters and on small phones |
| `integration_test` | one order in the real app |

`test/support/app_harness.dart` starts the whole app in a test, as any role, at any time of day:

```dart
final app = await startApp(tester, role: Role.rider, path: Paths.riderHome);
expect(find.text('Take it'), findsNWidgets(2));

// Somebody else does something: the shop cancels the first of the two orders.
final job = app.all.all(Col.orders).firstWhere((order) => order.isOpenJob);
app.as(app.person(Role.shopkeeper).id, 'cancelOrder', {'id': job.id, 'reason': 'Sold out'});
await app.settle();
expect(find.text('Take it'), findsOneWidget);
```

It leaves out the page that says who made the demo, unless it is given `madeBy: true`. The test on a phone starts the
real app, so it begins with that page.

## Pictures and films

Nothing here was recorded by hand. The app is drawn by its own tests, so that all pictures can be made again
after a change:

```sh
flutter test test/shots --dart-define=SHOT_SCALE=2   # Every screen, into build/shots
flutter test tool/media/pictures_test.dart           # The pictures of the roles, into docs/media
flutter test tool/media/one_order_test.dart          # The three phones in the README
flutter test tool/media/film_test.dart               # The film, into build/media/upchaar.mp4
```

In a test, time only goes by when the test says so. That is why every frame is taken at exactly the right moment
and the films run smoothly, however slow the computer is. The film takes about a quarter of an hour to make.

`docs/media/social.png` is the picture that shows when somebody shares a link to the project. GitHub takes it from
the settings of the repository, under "Social preview".

## Make a release

1. Raise `version` in `pubspec.yaml` and `appVersion` in `lib/core/brand.dart`. The number behind the `+` has to
   go up each time as well, because phones compare it. The files for the stores get a number of their own.
2. In `CHANGELOG.md`, give what stands under "Not released yet" the number and the date, and add the link at the
   bottom.
3. Before the very first release, run `bash tool/signing.sh` once. Without a key of your own, nobody can install
   the next version over this one.
4. Get it into `main`, then tag it:

   ```sh
   git tag v1.1.1
   git push origin v1.1.1
   ```

GitHub then runs all checks once more, builds the app and the server, and opens the
[release](https://github.com/jyflix/upchaar/releases) with the files, their checksums and the text from
`CHANGELOG.md`. A number that does not fit the one in `pubspec.yaml` stops it before anything is built.

The Android app gets [your own signature](phones.md#your-own-key) if its key is among the secrets of the repository,
`ANDROID_KEYSTORE` and `ANDROID_KEYSTORE_PASSWORD`. `bash tool/signing.sh` puts it there. Without it the app gets a
test key, and the release says so.

The files for the [stores](stores.md) are no part of a release, because they open at the pharmacy of whoever makes
them.

You can check that a file really was built by GitHub from this code:

```sh
gh attestation verify Upchaar-android.apk --repo jyflix/upchaar
```

Version 1.0.0 was built just before this repository got its name, so for that one write
`--repo jyflix/medicine-app`.

## Newer versions

Once a month, Dependabot opens pull requests with newer versions of the packages and of the Actions, and the
checks show whether the app still works with them.

Flutter itself is raised by hand, in `.github/actions/flutter/action.yml`. Each version of it is made for one
version of Gradle, of the Android plugin and of Kotlin. `flutter create` with the new version makes an empty app
that shows which. Copy them from its `android/gradle/wrapper/gradle-wrapper.properties` and
`android/settings.gradle.kts` into the same files here.

## What the names mean

The app and this repository are called Upchaar. The code has neutral names, so that the app can be called
something else without touching it: the app is the package `pharmacy`, the rules are `pharmacy_core`, and the
server is `pharmacy_server`. An app and a server recognise each other by the word `medicine-app`, the first name
of this repository.
