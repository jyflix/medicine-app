# Pillion

An app for a local pharmacy that delivers medicines, for Android and iPhone. Customers, the people
behind the counter, riders, the owner and support all use the same app, and each of them sees their
own version of it.

Everything in it is built around one idea: a capsule that splits and joins. The basket button, the
door code, the switches and the page that opens when you step into a role all move that way, and a
small scooter carries the rest.

![Twelve screens: choosing a role, ordering, following the scooter, reminders, packing, the till, the
rider's way and what a trip earned, the owner's day and a chat with support](docs/screens.webp)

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

## What is in it

**Customers** find medicines by brand, by what is in them or by what hurts, also in everyday Hindi
and other Indian languages. They order for themselves or somebody in the family, now or for a time
that suits them, and send a photo of the prescription. They watch the scooter come, hand over a code
at the door and pay there in cash, by UPI or by card, or from their wallet.

- Allergies, ages and doubles are checked before a medicine goes into the basket.
- What a prescription says becomes reminders with one tap, and the app says when a pack runs out.
- Questions about a medicine go straight to the pharmacist.
- If something is missing, the pharmacy offers another one, and the customer says yes or no.
- What they need every month comes again with one tap.
- Also: invoices, coupons, points, invitations, reviews, help and chat, and doses in a second
  language for somebody who is not sure in English.

**The shopkeeper's** phone rings when an order comes in, until somebody looks at it.

- They check a prescription medicine by medicine, and pack from a list that takes the batch that
  expires first.
- They see which rider is waiting at the counter, unpack a bag that comes back, and settle up with a
  rider in one go.
- They take orders by phone for people without the app.
- The till works with a barcode scanner, knows what regular customers usually buy and warns of their
  allergies.
- They keep batches, expiry dates and buying prices, write the list for the wholesaler and unpack
  the box when it comes.
- They call back a bad batch and see everybody who got it.
- In the evening they count the drawer, and the app says whether it fits.
- Bills can be printed. The register of prescriptions and all figures can be shared as tables.

**Riders** go online when they want to work. They take a job or leave it, follow the route with one
or more bags, show the UPI code at the door or work out the change, close the job with the
customer's code and see what they earned and which cash they carry.

**The owner** sees how the day goes and what is left after buying the goods, approves and blocks
people, and looks after prices, coupons, banners, the delivery area, opening hours and holidays,
wallets, reviews and reports. Everything the team changes is written down.

**Support** answers questions with the order beside them, gives money back item by item, and passes
on what the shop, the rider or the pharmacist has to do.

Everybody gets light and dark colours, large letters, a screen reader that reads it all, and less
motion if their phone asks for that.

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
  own. The same goes for what the app knows by itself, all in `packages/pharmacy_core/lib/src`: which
  brand names mean which medicine and which words mean which illness (`names.dart`), and what an
  allergy warns about (`safety.dart`).
- **Your languages.** The doses in Hindi, Kannada, Tamil and Telugu (`lib/core/dose_languages.dart`)
  and the search words (`names.dart`) were compared with what hospitals, health services and
  newspapers print. Ask somebody who grew up with each language to read them all the same.
- **Your numbers.** The emergency number on the help page is 112. If yours is another one, change it
  in `lib/features/account/help_screen.dart`.
- **Your papers.** Invoices show the tax for each rate and your licence number. They do not have HSN
  codes. The prescription register is kept even when a customer deletes their account. Ask your
  accountant and your drug inspector whether that is enough where you are.
- **Your privacy policy.** Both app stores ask for one. Put it on a web page and enter its address
  under Manage, Shop settings, Shop. From then on everybody can open it from Settings, from About and
  before they make an account. Google Play also wants a web page on which people can ask for their
  account to be deleted. A line about that on the same page, with your email address, is enough.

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
keytool -genkey -v -keystore ~/pharmacy.jks -keyalg RSA -keysize 2048 -validity 10000 -alias pharmacy
```

Then write `android/key.properties`, which git ignores:

```properties
storeFile=/home/you/pharmacy.jks
storePassword=the password of the file
keyAlias=pharmacy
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

With a paid account, take one more step in Xcode: select Runner, then Signing & Capabilities, "+
Capability", "Time Sensitive Notifications". Medicine reminders and the bell for new orders then get
through while a Focus such as Sleep is on. It is not in the project already because Apple does not
sign it for a free account, and with that you could not try the app on your own iPhone.

### Without a computer for it

GitHub can test and build both apps: on the page of the repository, Actions, "Test and build the
apps", "Run workflow". It only runs when somebody starts it, because the iPhone part uses ten times
as many of your free minutes. The Android app is ready to download there. The iPhone app is only
built to prove that it can be, and is not signed.

## Good to know

- **The iPhone app has not been built yet.** It was written and tested on Linux, where that is not
  possible. The code is the same for both, and every plugin supports iOS 15 and later.
- **News only arrives while the app runs.** Phones stop an app soon after somebody leaves it, an
  iPhone within seconds. So keep it on the screen of the phone at the counter, or that will not ring
  for new orders. Medicine reminders are planned on the phone and ring anyway. For news to reach a
  closed app, it needs push messages, which take a free Firebase account and an Apple key that belong
  to you.
- **Reminders are planned seven days ahead.** Whoever does not open the app for a week is asked to
  come back.
- **Phone numbers are not confirmed when somebody signs up.** Anybody can use the number of a
  neighbour. So the first time you pick an account at the till or for an order by phone, the app
  asks whether it is really them. Before you say yes, ask whether they signed up themselves, and
  call the number: from then on the account shows what you sell to it and where it goes. Until then
  a sale only gets their name and number. With made-up numbers somebody can also collect the reward
  for an invitation. Keep the reward small, or connect a service that sends codes by SMS.
- **Only shopkeepers check prescriptions**, not the owner. Whoever runs the shop alone needs an
  account of each kind.
- **Some medicines never leave with a rider.** Schedule H1 and X are only handed over at the counter,
  as we read the Indian rules for delivery. If yours are different, change `counterOnly` in
  `packages/pharmacy_core/lib/src/enums.dart`.
- **The till sells whole packs**, not single tablets.
- **There is no online payment.** Customers pay at the door in cash, by UPI or by card, or from their
  wallet. Money in the wallet comes from refunds, rewards and change left at the door.
- **The drawer only knows the money that went through the app.** Whoever takes some to the bank says
  so when they count, by changing what was in it before the first sale.
- **Buying prices are for one pack and without GST.** What is left of a sale is only as right as they
  are.
- **The streets on the map come from OpenStreetMap**, whose servers are run by volunteers. That is
  fine for a small shop. A busy one should use a paid provider: change `MapStyle` in
  `lib/core/map/map_style.dart`. Without a connection the app draws a simple map of its own.
- **One server is for one pharmacy.** There are no branches and no marketplace.
- **The name Pillion is only a working title.** It stands in `lib/core/brand.dart`, in
  `android/app/src/main/AndroidManifest.xml` and in `ios/Runner/Info.plist`.

## For developers

| Where | What |
| --- | --- |
| `packages/pharmacy_core` | Pure Dart: the records, the rules, who may see what, prices, the demo shop |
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
(cd packages/pharmacy_core && dart test)
(cd server && dart pub get && dart test)
```
