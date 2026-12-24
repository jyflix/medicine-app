# Pillion

An app for a local pharmacy that delivers medicines, for Android and iPhone. Customers, the people
behind the counter, riders, the owner and support all use the same app, and each of them sees their
own version of it.

Everything in it is built around one idea: a capsule that splits and joins. The basket button, the
door code, the switches and the page that opens when you step into a role all move that way, and a
small scooter carries the rest.

## Try it

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later.

```sh
flutter pub get
flutter run
```

The app starts as a demo: one pharmacy with 45 days of history, and it runs entirely on the phone.
Tap one of five people to step into their role. The others are played for you, so an order you place
as the customer is accepted, packed and delivered while you watch. Turn that off under Settings,
"Lively demo", if you would rather play every part yourself.

| Role | What they do |
| --- | --- |
| Customer | Orders, follows the scooter, sends prescriptions, keeps medicine reminders |
| Shopkeeper | Checks prescriptions, packs, sells over the counter, keeps the stock |
| Rider | Takes jobs, follows the route, hands over with a code, settles the cash |
| Admin | Sees how the day goes, manages people, prices, coupons, banners and settings |
| Support | Answers tickets and chats, refunds |

## Use it for a real pharmacy

The demo lives on one phone. To let many phones share one pharmacy, run the small server in
[`server/`](server/README.md) and connect the app to it: on the sign-in page, "Connect to your
pharmacy". It needs one cheap Linux machine and no database. It uses the same rules as the demo,
because both run the same code.

Then sign in as the admin and work through this list before the first customer orders:

- **Your shop.** Name, address, place on the map, opening hours, how far you deliver and what it
  costs.
- **Your medicines.** The demo's products are examples. Their prices are estimates, and which of
  them need a prescription is our reading of the Indian rules. A pharmacist has to check names,
  prices, tax, prescription marks and every medical sentence, whether you keep them or enter your
  own.
- **Your numbers.** The emergency number on the help page is 112. If yours is another one, change it
  in `lib/features/account/help_screen.dart`.
- **Your papers.** Invoices show the tax for each rate and your licence number. They do not have HSN
  codes. The prescription register is kept even when a customer deletes their account. Ask your
  accountant and your drug inspector whether that is enough where you are.
- **Your privacy policy.** Both app stores ask for one, and customers should be able to read it.

## Put it on phones

### Android

```sh
flutter build apk --release
```

This makes `build/app/outputs/flutter-apk/app-release.apk`, which installs on any phone with Android
7 or later. Without a key of your own it is signed with a test key. That is fine for trying it, but
app stores refuse it, and a phone that has it must uninstall it before it takes a version with
another key.

Make your key once, keep it safe and never put it in the repository:

```sh
keytool -genkey -v -keystore ~/pillion.jks -keyalg RSA -keysize 2048 -validity 10000 -alias pillion
```

Then write `android/key.properties`, which git ignores:

```properties
storeFile=/home/you/pillion.jks
storePassword=the password of the file
keyAlias=pillion
keyPassword=the password of the key
```

For Google Play, build with `flutter build appbundle --release`. Play asks why the app shows a
rider's position while it is in the background: the customer follows the delivery, and only while
there is one.

### iPhone

This takes a Mac with Xcode and an Apple developer account. Open `ios/Runner.xcworkspace` in Xcode
once and choose your team under Signing, then:

```sh
flutter build ipa --release
```

Apple asks the same question about the rider's position as Google does.

### Without a computer for it

GitHub can test and build both apps: on the page of the repository, Actions, "Test and build the
apps", "Run workflow". It only runs when somebody starts it, because the iPhone part uses ten times
as many of your free minutes. The Android app is ready to download there. The iPhone app is only
built to prove that it can be, and is not signed.

## Good to know

- **The iPhone app has not been built yet.** It was written and tested on Linux, where that is not
  possible. The code is the same for both, and every plugin supports iOS 15 and later.
- **News only arrives while the app runs.** Medicine reminders are planned on the phone and ring
  anyway. For news about orders to reach a closed app, it needs push messages, which take a free
  Firebase account and an Apple key that belong to you.
- **Reminders are planned seven days ahead.** Whoever does not open the app for a week is asked to
  come back.
- **There is no online payment.** Customers pay at the door in cash, by UPI or by card, or from their
  wallet. Money in the wallet comes from refunds and rewards.
- **The streets on the map come from OpenStreetMap**, whose servers are run by volunteers. That is
  fine for a small shop. A busy one should use a paid provider: change `MapStyle` in
  `lib/core/map/map_style.dart`. Without a connection the app draws a simple map of its own.
- **One server is for one pharmacy.** There are no branches and no marketplace.
- **The name Pillion is only a working title.** It stands in `lib/core/brand.dart`, in
  `android/app/src/main/AndroidManifest.xml` and in `ios/Runner/Info.plist`.

## For developers

| Where | What |
| --- | --- |
| `packages/pillion_core` | Pure Dart: the records, the rules, who may see what, prices, the demo shop |
| `lib/core` | Colours, motion, widgets, map, charts, phone services, the links to data |
| `lib/app` | Start-up, pages and tabs |
| `lib/features` | The screens, one folder for each area |
| `server` | The same rules behind HTTP and a live connection |

Every change goes through one command in the core, `Engine.run`, and every record a person gets goes
through one function, `viewOf`. So the demo and the server cannot disagree about who may do or see
what.

```sh
flutter analyze lib test
flutter test
(cd packages/pillion_core && dart test)
(cd server && dart pub get && dart test)
```
