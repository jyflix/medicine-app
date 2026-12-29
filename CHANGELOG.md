# What is new

Every release, with what it means for the people who use it. The versions follow
[Semantic Versioning](https://semver.org): the first number changes when something old stops working,
the second when something is new, and the third when something was repaired.

## Not released yet

Nothing so far.

## [1.1.0] - 2026-12-29

Ready for Google Play and the App Store: the privacy policy is always at hand, whatever does not belong
in a review or a message can be reported, and a pharmacy can have an app that opens at its own door.

**Everybody**

- The privacy policy and the terms of use can be read everywhere, also in the demo, and a new account
  needs a tick for them
- Reviews and messages can be reported, and rude reviews are not accepted
- Reviews go together with a deleted account, and somebody whom the pharmacy has blocked can delete theirs
  too
- The app says more clearly when and why it uses the location
- The page of a medicine leads to more about what is in it, at MedlinePlus of the US National Library of
  Medicine
- The pharmacist of the demo only reads the samples, and says so. Before, a photo of any paper passed

**The owner**

- A version for the stores, which opens at your own pharmacy and only talks over encrypted connections
- The release has an app bundle for Google Play, and one command builds the app for the App Store on a
  Mac. The page "Into the stores", `docs/stores.md`, leads through the rest
- A server with the demo pharmacy can have a password of its own, for people who check the app
- Shop settings that were saved do not look unsaved any more when the shop has tidied what was typed

## [1.0.0] - 2026-12-28

The first version: one app for a local pharmacy that delivers medicines, for Android and iPhone, with
a small server that the pharmacy runs itself.

**Customers**

- Find medicines by brand, by what is in them, by what hurts, and by everyday words in seven Indian
  languages
- Order for themselves or the family, now or for a time that suits them, with a photo of the
  prescription
- Follow the scooter on the map, hand over a code at the door, and pay in cash, by UPI, by card or from
  the wallet
- Reminders for every dose, from the prescription with one tap, and a word when a pack runs out
- What they need every month is remembered and one tap away
- Questions to the pharmacist, coupons, points, invoices and reviews

**The pharmacy**

- New orders ring at the counter, again and again for five minutes or until somebody touches the phone.
  For that, the app has to stay open there
- Check prescriptions, pack with a list that knows batches and expiry dates, and offer something else
  for what is missing
- A till for people who walk in, orders by phone, a drawer that is counted in the evening
- Stock with batches, buying prices, lists for the wholesaler, and recalls

**Riders**

- Take a job or pass, up to three bags at once, with the way there, the change, the codes and the
  earnings

**The owner and support**

- Sales, reports, people, prices, coupons, banners, the delivery area, opening hours and holidays
- Every question together with the order it is about, and money back item by item

**Everybody**

- A demo pharmacy with 45 days of history that runs on the phone itself, without an account or a server
- Light and dark colours, large letters, screen readers and less motion
- A server without a database that keeps the whole shop in one folder

[1.1.0]: https://github.com/jyflix/upchaar/releases/tag/v1.1.0
[1.0.0]: https://github.com/jyflix/upchaar/releases/tag/v1.0.0
