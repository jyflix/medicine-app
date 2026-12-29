# Run a real pharmacy with it

What it takes to get from the demo to the first real order. You need
[permission](../README.md#licence) to use it, somebody who knows a little Linux for the server, and a
pharmacist who reads every medical sentence before customers do.

1. [Is it for you?](#is-it-for-you)
2. [What you need](#what-you-need)
3. [Get the shop ready](#get-the-shop-ready)
4. [What a pharmacist has to check](#what-a-pharmacist-has-to-check)
5. [Papers and privacy](#papers-and-privacy)
6. [Your customers and riders](#your-customers-and-riders)
7. [Good to know](#good-to-know)

## Is it for you?

It is made for one local pharmacy in India that has riders of its own: with UPI, GST, the drug schedules
and the emergency number 112. Another country is possible, see
[Make it yours](make-it-yours.md#another-country). It is not a marketplace, and it has no branches.

The project is young. It was tested with thousands of automatic tests and with orders on a simulated
Android phone and a simulated iPhone, but nobody has told us yet about a pharmacy that runs on it. Start
small, with a few customers you know, and keep your old way of taking orders next to it for a while.

## What you need

- **A small Linux machine that is always on,** and a name on the internet that leads to it. A cheap rented
  server is enough. [The server's own page](../server/README.md) goes through it step by step.
- **The app with your own signature** on the phones of your team and your customers, see
  [On phones](phones.md). If you want it in the app stores, Google and Apple each ask for an account that
  costs money, for a D-U-N-S number, which is free, and for more. It takes some weeks, so read
  [Into the stores](stores.md) early.
- **One phone or tablet for the counter** that stays plugged in, with the app open. It is the one that
  rings.

## Get the shop ready

Connect the app to your server: on the sign-in page, "Connect to your pharmacy". An app that was
[built for your pharmacy](make-it-yours.md#one-pharmacy-or-a-store) is there already. Sign in as the admin
with the password that the server showed at its first start, and change it.

The app then leads you through seven steps: put the shop on the map, fill in who you are, check the hours,
fill the shelves, add a pharmacist, add a rider, open the shop. This is what a new shop starts with, so
that you know what to look at:

| | At the start |
| --- | --- |
| The shop | closed, open from 8 to 22 o'clock once you open it, every day |
| Place on the map | none. Nobody can order before it is set |
| Delivery | up to 8 km in a straight line, ₹30, free above ₹500 |
| Riders | ₹25 for a trip and ₹8 for each kilometre |
| Points | 2 for every ₹100, no reward for invitations |
| Medicines | none. Only the categories are there |

**Who is who.** The owner is an "admin". The pharmacist and everybody else at the counter are
"shopkeepers". Only shopkeepers check prescriptions, so whoever runs the shop alone needs an account of
each kind, each with a phone number of its own.

**Shop settings that are easy to forget:**

- The **UPI ID**. Without it no rider and no till can show a code to pay with.
- Your **GST number**. With it the paper is called "Tax invoice", without it "Invoice".
- Your **drug licence number**, which stands on every invoice.
- The **phone number** that customers see when they need help.

**Your medicines** are typed in one by one, in Stock, "Add a product". There is no way yet to load them from
a file. Somebody who can program can send them to the server with the call `saveProduct`.
[The protocol](../server/PROTOCOL.md) shows how to make a call, and the fields are those of `Product` in
`packages/pharmacy_core/lib/src/models/catalog.dart`. Prices are in paise. Always send `schedule` and
`gstPercent`: without them a medicine is sold without a prescription and with 5% GST.

## What a pharmacist has to check

The products of the demo are examples. Their prices are estimates, and which of them need a prescription is
our reading of the Indian rules. Do not take anything from there without looking at it.

- **Every product you enter:** name, what is in it, strength, price, tax, prescription mark, the youngest
  age, and each medical sentence.
- **What the app knows by itself,** all in `packages/pharmacy_core/lib/src`: which brand names mean which
  medicine and which words mean which illness (`names.dart`), and what an allergy warns about
  (`safety.dart`).
- **The other languages.** The doses in Hindi, Kannada, Tamil and Telugu
  (`lib/core/dose_languages.dart`) and the search words (`names.dart`) were compared with what hospitals,
  health services and newspapers print. Ask somebody who grew up with each language to read them all the
  same.

Know what the app does with allergies: the page of a medicine, the basket and the counter point out an
allergy in the family and the same ingredient twice. That is a question for the pharmacist. It never stops
anybody.

## Papers and privacy

- **Invoices** show your licence number and, once you have entered your GST number, the tax for each rate.
  Without a GST number they show no GST, because only a registered shop may collect it. They do not have
  HSN codes, and no tax is worked out for delivery and packing. Ask your accountant whether that is enough
  for you.
- **The composition scheme is not supported.** A shop in it has to give a "bill of supply" without GST. With
  a GST number the app always prints a tax invoice, so do not hand out its invoices if you are in that
  scheme.
- **The prescription register** is written by itself. It keeps the patient and the doctor even when a
  customer deletes their account. Ask your drug inspector whether it has everything that is needed where
  you are.
- **Whoever deletes their account** takes along what they wrote, their reviews and stars too. Past bills
  stay, without the name and the number.
- **Some medicines never leave with a rider.** Schedule H1 and X are only handed over at the counter, as we
  read the Indian rules for delivery (G.S.R. 220(E) of March 2020). If yours are different, change
  `counterOnly` in `packages/pharmacy_core/lib/src/enums.dart`.
- **Some medicines you have to keep back yourself.** The same rules leave out narcotic and psychotropic
  medicines. Some of these are only in Schedule H, such as lorazepam and clonazepam, and the app does not
  know them. Enter them as Schedule H1, then they stay at the counter too.
- **Delivery has more rules.** The same text only allows it within the shop's own revenue district, with a
  prescription that is at most 7 days old, or 30 days for a long illness. The app checks neither, so look at
  the date on the paper yourself. The days that you choose under "Valid for" count from your yes, not from
  that date. Ask your drug inspector what applies to you today, also to prescriptions sent as a photo.
- **A privacy policy** is what both app stores ask for, and in many countries the law. The app has one inside,
  and terms of use too. Everybody can read both before they sign in, in Settings and in About, and whoever signs
  up says yes to them. They speak for you, so read them. The stores want the policy on a web page as well. Enter
  the address of yours under Manage, Shop settings, Shop, and the app opens that page instead of its own. Google
  Play also wants a web page on which people can ask for their account to be deleted. It can be the same page,
  but that part needs a heading of its own that is easy to find, the name of the app, your email address, and
  what you keep, such as the prescription register.

This is where data goes, so that you can write that page:

| What | Where |
| --- | --- |
| Accounts, orders, prescriptions, chats, reminders | only to your server, and to the phones of those who may see them |
| The place of a rider | to your server, only while a bag is on its way |
| The part of the map that somebody looks at | to the map server, OpenStreetMap unless you change it |
| An address or a phone number | to Google Maps, Apple Maps or WhatsApp, only when somebody taps the button for it |
| The medicine that somebody wants to read more about | to MedlinePlus of the US National Library of Medicine, only when somebody taps the row for it |
| A copy of what somebody may see | on their phone, until they sign out. Backups of the phone do not contain it |

There is no tracking, no advertising and nothing that counts visitors.

## Your customers and riders

- **Customers** can order as soon as they have signed up. Each of them types the address of your server
  once, on the sign-in page, unless your app [has it already](stores.md#five-settings). "Tell your customers"
  writes a message with everything they need to know.
- **Riders and shopkeepers** sign up by themselves and wait for your yes, or you add them under People, "Add
  a team member".
- **Phone numbers are not confirmed.** Anybody can sign up with the number of a neighbour. So the first
  time you pick an account at the till or for an order by phone, the app asks whether it is really them.
  Before you say yes, ask whether they signed up themselves, and call the number: from then on the account
  shows what you sell to it and where it goes. Until then a sale only gets their name and number.
- **Look at what people report.** On your overview, "Needs you" shows every review and message that somebody
  has reported. Hide the review or block whoever wrote it, and answer soon, because the app stores expect
  that. The app itself only turns away reviews with plainly rude words. That list is short, in English and
  Hindi, and stands in `packages/pharmacy_core/lib/src/manners.dart`.
- **Keep the reward for invitations small,** or leave it at nothing. With made-up numbers somebody can
  collect it again and again. Confirming numbers by SMS would need work from a programmer.
- **A customer whom you block** keeps the medicine reminders and can still delete the account, as long as
  they stay signed in. Whoever signs up again with the same number is blocked from the start, until you let
  them in.

## Good to know

- **News only arrives while the app runs.** Phones stop an app soon after somebody leaves it, an iPhone
  within seconds. So keep it open on the phone at the counter, or that will not ring for new orders. While
  the shop is open the app keeps the screen on by itself. For news to reach a closed app it would need push
  messages, which take a Firebase account and an Apple key that belong to you, and some programming.
- **Medicine reminders ring anyway,** because they are planned on the phone, seven days ahead. Whoever does
  not open the app for a week is asked to come back. Some Android phones ring a few minutes late until
  the app may set exact alarms, and it asks for that.
- **Without the connection nobody can sell, order or pack.** Phones show what they had last until the server
  is back. Think of a paper pad for that hour.
- **The way on the map is an estimate.** The app draws a line along made-up blocks between the shop and the
  door, on average a quarter longer than the straight line. The minutes, and the kilometres that a rider is
  paid for, come from it. For the real way there is the button "Directions". Only the demo has real roads.
- **The streets on the map come from OpenStreetMap,** whose servers are run by volunteers and make no promise
  to shops. That is fine for a small one. A busy one should pay for a map service, see
  [Make it yours](make-it-yours.md#the-map).
- **The till sells whole packs,** not single tablets.
- **There is no online payment.** Customers pay at the door in cash, by UPI or by card, or from their wallet.
  Money gets into the wallet by refunds, rewards, change left at the door, and by you: the owner and support
  can put in up to ₹5,000 at a time, for example to make good for something.
- **Nobody checks whether a UPI payment arrived.** Look at the bank's own app before the medicine leaves your
  hand.
- **The drawer only knows the money that went through the app.** Whoever takes some to the bank says so when
  they count, by changing what was in it before the first sale.
- **Buying prices are for one pack and without GST.** What is left of a sale is only as right as they are.
- **What the team does with money, prices, stock and people is written down** and can be read under Manage,
  "Activity log". Banners, categories and the texts of products are not in it.
- **One server is for one pharmacy.**
