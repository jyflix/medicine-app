# Upchaar

[![Checks](https://github.com/jyflix/upchaar/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/jyflix/upchaar/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/jyflix/upchaar?label=Release&color=087F5B)](https://github.com/jyflix/upchaar/releases/latest)
[![Flutter 3.50](https://img.shields.io/badge/Flutter-3.50-2554D0)](https://flutter.dev)
[![Android 7 or later](https://img.shields.io/badge/Android-7_or_later-7A2E74)](docs/phones.md#android)
[![iOS 15 or later](https://img.shields.io/badge/iOS-15_or_later-0B6E80)](docs/phones.md#iphone)

**One app for a local pharmacy that delivers medicines, for Android and iPhone.** Customers order, the
shop packs, riders deliver, the owner manages everything, and support helps. All five use the same app,
each with their own pages. A small server that you run yourself connects their phones.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/one-order-still.webp">
  <img src="docs/media/one-order.webp" alt="One order on three phones at the same time. The customer places it, the shop accepts and packs it, the rider takes it, collects it with a code and rides to the door, where the customer reads out another code.">
</picture>

**[Get the Android app](https://github.com/jyflix/upchaar/releases/latest/download/Upchaar-android.apk)** ·
**[Watch the film](https://github.com/jyflix/upchaar/releases/latest/download/Upchaar-film.mp4)** ·
**[See everything it can do](docs/features.md)** ·
**[Run your own pharmacy](docs/real-pharmacy.md)**

Upchaar (उपचार) is Hindi for treatment. The design has one idea: a capsule that splits and joins. You
find it in the basket, the switches, the delivery code and the way a page opens.

## Try it

**On an Android phone:** download the app from the
[latest release](https://github.com/jyflix/upchaar/releases/latest), open the file and allow your
browser to install it.

**On an iPhone** there is nothing to download, because Apple only lets people install apps from the App
Store or from their own computer. With a Mac you can [put it on yours](docs/phones.md#iphone).

**From the code,** with [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later and a
phone, an Android emulator or, on a Mac, an iPhone simulator:

```sh
git clone https://github.com/jyflix/upchaar.git
cd upchaar
flutter pub get
flutter run
```

The app opens with a page that says who made it: [youcric.in](https://youcric.in). Behind "Open the demo" is
a demo pharmacy that has 45 days of orders and runs entirely on the phone, without a server. Choose a
role under "Login as", type any mobile number, and you are in. The other people are played for you, so
an order you place as the customer is accepted, packed and delivered while you watch. On the account
page, "Switch role" takes you to another role, and "Reset demo" starts again from the first day.

![The start of the demo: the page that says it was made by youcric.in, by day and by night, then the tour, and the five roles to choose from](docs/media/start.webp)

## Five people, one app

### Customers

Search by brand, ingredient or symptom, also in everyday Hindi and six other Indian languages. Order for
yourself or the family, upload a prescription, track the order on the map and share a code at the door.
Once the pharmacist has typed in the doses, one tap turns a prescription into reminders. Questions go
straight to the pharmacist.

![Four screens of the customer: the home page, a medicine with cheaper alternatives, live tracking on the map, and today's doses](docs/media/customer.webp)

### The shop

The phone at the counter rings when an order comes in. Review the prescription medicine by medicine, and
pack from a list that knows batches and expiry dates. Sales at the counter, orders by phone, purchases, recalls and
the cash drawer are in the same app and use the same stock.

![Four screens of the shop: today's work, a prescription to review, an order being packed, and a sale at the counter](docs/media/shopkeeper.webp)

### Riders

Go online, look at the trip on the map, and accept or decline. The app is made for a phone on a
handlebar: large words, one step at a time, navigation and street view, the change worked out, and the
earnings of the day.

![Four screens of the rider: two offers with their trips on a map, the way to the customer, the change to give back, and a finished delivery](docs/media/rider.webp)

### The owner

Sales, profit and orders for today or any other day, live riders on a map, approvals, staff, prices,
coupons and notifications.

![Four screens of the owner: the overview with a live map, the reports, approvals, and the delivery area](docs/media/admin.webp)

### Support

Every question comes with its order. Refund single items, and pass a question about a medicine to the
pharmacist with one tap.

![Four screens of support: the open chats, a conversation, a refund for one item, and an order on its way](docs/media/support.webp)

### Everybody

Light and dark, five text sizes, support for screen readers, and reduced motion.

![Four screens in dark colours: customer, shop, rider and owner](docs/media/dark.webp)

[docs/features.md](docs/features.md) has the whole list, role by role.

## Your own pharmacy

The demo lives on one phone. For a real shop, a small server lets all phones share one pharmacy:

- **One program and one folder.** No database and no cloud account. What you pay for is the machine, its
  name on the internet and, for Google Play or for other people's iPhones, an account with Google or
  Apple.
- **The same rules as the demo,** because both run the same code.
- **Your data stays with you.** Nothing counts or tracks your customers. Only the streets on the map come
  from outside, from OpenStreetMap unless you change it.

```sh
cd server
dart pub get
dart run bin/server.dart --demo
```

This starts a demo that several phones can share. Then tell the app the address of your computer in the
same Wi-Fi, from the folder of the app:

```sh
flutter run --dart-define=PHARMACY_SERVER=http://192.168.1.10:8080
```

Nobody is played for you here. Sign in with `55500 00001` as the customer, `55500 00002` as the
shopkeeper, `55500 00003` as the rider, `55500 00004` as the admin or `55500 00005` as support. The
password is always `demo123`.

For a real pharmacy you need [permission](#licence) first. Then:

1. [Set up the server](server/README.md) on a machine that is always on.
2. [Get the shop ready](docs/real-pharmacy.md): what to fill in, and what a pharmacist has to check
   before the first customer orders.
3. [Put the app on phones](docs/phones.md) with your own signature, and [into the stores](docs/stores.md)
   if you like.
4. [Make it yours](docs/make-it-yours.md): name, colours, icon, languages and country.

## How it is built

```mermaid
flowchart TB
    screens["Screens<br>lib/features"] --> api["One link to the data<br>lib/core/backend"]
    api -->|demo| engine
    api <-->|"real pharmacy:<br>HTTPS and a live link"| server["Server<br>server"]
    server --> engine["Rules, prices, who sees what<br>packages/pharmacy_core"]
```

Everything people do goes through one function in the core, and what a phone is sent goes through
another. The demo and the server run the same core, so they cannot disagree about who may do or see
what. Every change is tested on Linux, built for Android, iPhone and Docker, and played through on a
simulated Android phone and a simulated iPhone before it counts as good.

| Where | What |
| --- | --- |
| [`packages/pharmacy_core`](packages/pharmacy_core) | Pure Dart: the records, the rules, prices, who may see what, the demo pharmacy |
| [`lib/core`](lib/core) | Colours, motion, widgets, map, charts, phone services, the links to the data |
| [`lib/app`](lib/app) | Start-up, pages and tabs |
| [`lib/features`](lib/features) | The screens, one folder for each area |
| [`server`](server) | The same rules behind HTTP and a live connection |

## Documents

| Document | What it is about |
| --- | --- |
| [Features](docs/features.md) | Everything the app can do, role by role |
| [Run a real pharmacy](docs/real-pharmacy.md) | From an empty shop to the first order, and what to check |
| [The server](server/README.md) | Set up, back up, restore, update |
| [On phones](docs/phones.md) | Build, sign and hand out the Android and iPhone apps |
| [Into the stores](docs/stores.md) | Google Play and the App Store: what they ask for, and what to answer |
| [Make it yours](docs/make-it-yours.md) | Name, icon, colours, languages, country |
| [Development](docs/development.md) | Set up a computer, run the tests, make pictures and releases |
| [Architecture](docs/architecture.md) | How a tap becomes a change on another phone |
| [Protocol](server/PROTOCOL.md) | How the app and the server talk |
| [What is new](CHANGELOG.md) | Every version |

## Good to know

- **It is made for India:** UPI, GST, the drug schedules and the emergency number 112. Phone numbers
  and currencies of other countries work, and [Make it yours](docs/make-it-yours.md#another-country)
  says what to change for the rest.
- **The pages are in English.** The search also understands everyday words in seven Indian languages, and
  doses can show in Hindi, Kannada, Tamil or Telugu.
  [Translating the rest](docs/make-it-yours.md#languages) takes a programmer.
- **News only arrives while the app runs.** There are no push messages, because they need accounts with
  Google and Apple that belong to you. Keep the app open on the phone at the counter. Medicine reminders
  ring anyway.
- **The counter needs the connection.** Without it, phones show what they had last, and nobody can sell
  or order until it is back.
- **There is no online payment.** People pay at the door in cash, by UPI or by card, or from their
  wallet.
- **One server is for one pharmacy.** There are no branches and no marketplace.

[The rest of that list](docs/real-pharmacy.md#good-to-know) is about running a shop with it.

## Not medical advice

The app helps a pharmacy to do its work. It does not replace the pharmacist or a doctor. Names, prices,
prescription marks and medical sentences of the demo are examples: a pharmacist has to check each of
them before real people order. The app points out allergies and the same ingredient twice, but it never
decides whether a medicine is safe for somebody.

## Help out

Ideas, reports and repairs are welcome, and so are pharmacists who read the medical sentences.
[CONTRIBUTING.md](CONTRIBUTING.md) says how to start. If you find a hole in the safety of the app,
please tell us [in private](SECURITY.md).

## Licence

All rights reserved. The code is public so that you can read it, and you are welcome to try the app and
the demo. For anything else you need permission, for example to use the code in something of your own or
to run a real pharmacy with it. Please [ask](https://github.com/jyflix/upchaar/issues/new/choose)
first. [LICENSE](LICENSE) has the details.

Three things belong to others: the fonts in `assets/fonts`
([SIL Open Font License](assets/licenses)), the name and the logo of [YouCric](https://youcric.in) in
`lib/core/art/youcric.dart`, and the roads of the demo in
`packages/pharmacy_core/lib/src/seed/demo_people.dart`, which are map data
© [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) under the
[Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) names everything else that is in the app and the server.

Medicine brands such as Crocin and Dolo belong to their owners. The app knows these names so that the
search understands people, and none of the companies has anything to do with this project. The shop,
the people and the makers in the demo are invented.
