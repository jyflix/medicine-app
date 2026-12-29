# When something is not safe

The app holds prescriptions, addresses and money, so please tell us about every hole you find, small
ones too.

## How to report it

**Do not open an issue for it**, because everybody can read those. Instead:

1. Open [Report a vulnerability](https://github.com/jyflix/upchaar/security/advisories/new). Only
   you and the people who look after this project can read what you write there.
2. Say what somebody could do with it, and how to try it, step by step. The demo is enough for most
   things: `dart run bin/server.dart --demo` in the folder `server`.
3. Never try anything on the server of a pharmacy that is not yours.

If GitHub does not show you that page, open an issue that only says that you have found something, without
saying what. We then find a way to talk in private.

You hear from us as soon as somebody has read it. Once it is repaired, the notes of the release say
what was wrong, and thank you by name if you like.

## Which versions are looked after

Only the newest [release](https://github.com/jyflix/upchaar/releases) and `main`. There are no
repairs for older versions, because every version reads the data of all earlier ones.

## What is protected, and how

- **Who may do and see what** is decided on the server, in one place for each: `Engine.run` checks the
  role before every command, and `viewOf` decides about every record before it goes to a phone. There is one
  exception: with `addressesOf`, shopkeepers and admins look up the saved addresses of a customer who orders
  by phone. The tests go through all commands and all roles.
- **Passwords** are kept as salted PBKDF2-HMAC-SHA256 hashes with 600,000 rounds, as
  [OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html) recommends.
  After 6 wrong ones for an account every further try has to wait, twice as long each time, up to 15
  minutes. The right password or an hour without a try ends that.
- **Sign-ins** are random tokens of 32 bytes. The server only keeps their hashes, and the phone keeps
  its token where the system keeps secrets (Keystore on Android, Keychain on iPhone).
- **On the phone** lies a copy of what the person may see, so that the app works without a connection.
  It goes when they sign out, together with their basket and the copies of photos and invoices that the
  camera and the share menu leave behind. Backups of the phone do not contain it.
- **On the way**, the app insists on HTTPS. It only does without inside a private network, and an app that
  was built for a store not even there.
- **In the log** of the server stands nothing about customers.
- **Nobody else gets the data of the shop.** There is no tracking, no advertising and no counting of visitors.
  Only the streets on a map come from outside, from OpenStreetMap unless the shop changes that. Its servers
  can tell what part of town somebody looks at. "Street map" in the settings of the app switches it off. An
  address or a phone number goes to Google Maps, Apple Maps or WhatsApp only when somebody taps the button
  for it, and MedlinePlus of the US National Library of Medicine only hears of a medicine when somebody
  wants to read more about it there.

[docs/architecture.md](docs/architecture.md) and [server/PROTOCOL.md](server/PROTOCOL.md) have the
details.

## If you run a pharmacy with it

- Leave no phone unlocked at the counter, and give everybody an account of their own.
- Block an account as soon as somebody leaves. From then on it sees and can do next to nothing.
- Install new versions of the server soon, and keep backups where nobody else can read them.
- Put the server behind HTTPS as [server/README.md](server/README.md) describes, and set
  `PHARMACY_BEHIND_PROXY=1` only if there really is a proxy in front of it.
