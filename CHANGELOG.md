# What is new

Every release, with what it means for the people who use it. The versions follow
[Semantic Versioning](https://semver.org): the first number changes when something old stops working,
the second when something is new, and the third when something was repaired.

## [1.1.1] - 2027-01-02

Everything that it takes to bring the app of a real pharmacy into the stores, with one command for each part. And
the demo says who made it.

**The demo**

- It opens with a page that says it was made by [youcric.in](https://youcric.in), with a button for the website at
  the top right. It is day there in the light theme and night in the dark one, the letters of the logo hop in, and the
  scooter pulls the app in behind it. An app for a pharmacy or for a store has no such page

**Whoever runs a pharmacy**

- One command sets up the server on a rented machine with Ubuntu or Debian: the program, HTTPS, a backup every day,
  and if you like a second pharmacy for the people who check the app for a store. The same command updates it
- Every file for a store gets a build number of its own, because Google and Apple take each number only once
- The file for Google Play is ready in less than ten minutes, and always opens at your pharmacy. It is no part of a
  release any more, where it was the demo until somebody had filled in the address, and the stores refuse demos
- The apps for both stores are only built when the servers that they belong to answer
- When Google wants to see that the key of the app is yours, one command makes the file that proves it
- An update from a store can bring another address for the server. Until now everybody stayed at the old one
- In the pharmacy for the reviewers, nobody can delete, block or take over the accounts that they all use

**Customers**

- Another maker of a prescription medicine: the page says that the prescription has to allow it

## [1.1.0] - 2026-12-29

A clearer app: plain words and fewer of them, more room, buttons that look like buttons, and pages that keep
their layout at every text size. It is also ready for Google Play and the App Store.

**Everybody**

- Titles, buttons and messages are short and say what they do
- Five text sizes, and every page looks right in each of them, from Small to Largest
- Choose a role under "Login as", type any mobile number, and you are in. "Skip" is a button at the top right
- "Switch role" and "Reset demo" are on every account page
- About shows what the app does for each role. The settings for the demo and for the map are gone, and so is
  "Connect to your pharmacy": the app of a pharmacy is built for its server
- Deleting an account shows at a glance what goes and what stays
- The privacy policy and the terms of use can be read everywhere, also in the demo, and a new account
  needs a tick for them
- Reviews and messages can be reported, and rude reviews are not accepted
- Reviews go together with a deleted account, and somebody whom the pharmacy has blocked can delete theirs
  too
- The app says more clearly when and why it uses the location
- The page of a medicine leads to more about what is in it, at MedlinePlus of the US National Library of
  Medicine
- The pharmacist of the demo only reads the samples, and says so. Before, a photo of any paper passed

**Customers**

- "Track order" shows the order on the map, and "Reorder" puts a past order into the basket with one tap
- Round add buttons in the shop and in Care, where "Running low" has room for the medicine again
- One tap marks a dose as taken, and a refill plan or a prescription fills the basket with "Add all"

**Riders**

- A new order shows the trip on a map and the pay in large numbers. Swipe to accept it, or tap "Decline"
- Each step of a delivery has one title and one large button. "Navigate" opens the way, "Street view" the building

**The pharmacy**

- Today shows the work as pictures with a number each, and an order shows its packs as pictures
- The counter has the banknotes to tap, and the change in large numbers
- Each medicine of a prescription is marked as found or not found, with the allergies beside it
- Sending an order home takes five short steps, and a new product one form
- The cash drawer shows what should be in it, and how earlier days went
- One sheet settles up with a rider: the cash to collect, the pay due, or both

**The owner and support**

- Figures for any day: tap the date on the overview or in the reports, and choose it in the calendar
- "Send notification" asks first who gets it: everyone, or only customers, shopkeepers, riders or support
- Every group of the shop settings has a page of its own, with large fields
- Support sees which orders are late, and an order has its people, items and bill on one page
- The three dots in a chat only show while somebody is typing, and never stay behind
- A version for the stores, which opens at your own pharmacy and only talks over encrypted connections
- The release has an app bundle for Google Play, and one command builds the app for the App Store on a
  Mac. The page "Into the stores", `docs/stores.md`, leads through the rest
- A server with the demo pharmacy can have a password of its own, for people who check the app for a store.
  The app takes them there when they sign in with a number of the demo
- Shop settings that were saved do not look unsaved any more when the shop has tidied what was typed

## [1.0.0] - 2026-12-28

The first version: one app for a local pharmacy that delivers medicines, for Android and iPhone, with
a small server that the pharmacy runs itself.

**Customers**

- Find medicines by brand, by what is in them, by what hurts, and by everyday words in seven Indian
  languages
- Order for themselves or the family, now or for a time that suits them, with a photo of the
  prescription
- Track the order on the map, hand over a code at the door, and pay in cash, by UPI, by card or from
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

[1.1.1]: https://github.com/jyflix/upchaar/releases/tag/v1.1.1
[1.1.0]: https://github.com/jyflix/upchaar/releases/tag/v1.1.0
[1.0.0]: https://github.com/jyflix/upchaar/releases/tag/v1.0.0
