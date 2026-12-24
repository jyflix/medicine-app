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
