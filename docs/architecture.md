# Architecture

How a tap on one phone becomes a change on another, and where to look when you want to change something.

- [The big picture](#the-big-picture)
- [One tap, step by step](#one-tap-step-by-step)
- [The core](#the-core)
- [The app](#the-app)
- [The server](#the-server)
- [The demo](#the-demo)
- [Add something new](#add-something-new)

## The big picture

```mermaid
flowchart TB
    subgraph phone [On every phone]
        screens["Screens<br>lib/features"]
        state["What this person may see<br>lib/core/state"]
        backend{{"Backend<br>lib/core/backend"}}
        screens -->|read| state
        screens -->|commands| backend
        backend -->|changes| state
    end
    subgraph core [packages/pharmacy_core]
        engine["Engine<br>rules, prices, money"]
        access["viewOf<br>who sees what"]
        engine --> access
    end
    backend <-->|"demo: on the phone"| core
    backend <-->|"real pharmacy: HTTPS and a WebSocket"| server
    server["server<br>sign-in, journal, photos"] <--> core
```

Three packages:

| Package | What it knows | What it does not know |
| --- | --- | --- |
| `pharmacy_core` | records, rules, prices, who may see what, the demo's data | Flutter, files, the network |
| `pharmacy_server` | sign-in tokens, files, HTTP, the live link, limits | any rule of the shop |
| `pharmacy` (the app) | screens, motion, phone services | any rule either. It asks the core |

A rule is written once, in the core. The app uses the same functions to show in advance what the engine will
say, such as the total of a basket. If the two ever disagreed, the engine would win and the order would not
go through.

## One tap, step by step

A rider swipes "Take it":

1. The screen calls `ref.read(apiProvider).takeJob(id)`. `PharmacyApi` in
   [`api.dart`](../packages/pharmacy_core/lib/src/api.dart) has one method for each command and turns it into a
   name and plain JSON.
2. In the demo `LocalBackend` passes that to the engine on the phone. Connected to a pharmacy,
   `RemoteBackend` sends it as `POST /v1/call/takeJob`, with a key of its own, so that a lost answer never
   makes it happen twice.
3. `Engine.run` checks that the account exists, is not blocked, has the right role and is approved. Then the
   command does its work. It either does everything or throws an `AppFault` and leaves nothing behind.
4. The engine tells which records changed. The server writes them to its journal and waits until they are safe on
   the disk.
5. Everybody who may see one of these records gets it over the live link, as `viewOf` lets them see it. The
   other riders are told to remove the offer.
6. On each phone, `Backend.db` changes, and exactly those widgets that watch these records are built again. The
   card of the order folds out, and the customer sees who will bring the order.

## The core

`packages/pharmacy_core/lib/src`:

| Where | What |
| --- | --- |
| `models/`, `enums.dart` | the records. They cannot be changed, only copied. `fromJson` can read what older versions wrote |
| `db.dart` | 19 kinds of records in memory, `Col` for each kind, and `Delta`, a set of changes |
| `engine/` | the commands, one file for each area, each beginning with a list of its commands and who may use them |
| `rules.dart` | questions that both the engine and the screens ask: may this be cancelled, which slots are there |
| `pricing.dart`, `money.dart` | a price is a whole number of paise, never a fraction |
| `access.dart` | `viewOf`: the one place that decides who sees what |
| `search.dart`, `names.dart`, `safety.dart` | the search, the words people use, allergies and doubles |
| `seed/`, `demo/` | the demo pharmacy, and the people in it who act by themselves |

Good to know when you work on it:

- **Time comes from outside.** The engine asks its `clock`, never the computer, so tests can put it anywhere.
  While a command runs, the clock stands still.
- **What happens by the clock is in `Engine.tick`,** which runs once a minute: reminders for the shop, refills
  that are due, offers that nobody answered.
- **A refusal is for two readers.** An `AppFault` has a code for the program and a sentence for the person.
- **Phones do not get everything.** The team gets what is open and 100 days of finished work. Older money comes
  as one entry, "Carried forward", so that the sums still fit.

## The app

`lib/core` does not know the screens, `lib/features` has one folder for each area, and `lib/app` ties them
together. An area never uses files of another one. What several need is in `lib/features/common`, or in
`lib/features/staff` if customers never see it. `test/core/areas_test.dart` checks that.

| Where | What |
| --- | --- |
| `lib/main.dart`, `lib/app/boot.dart` | the opening. The first page is built behind the closed capsule |
| `lib/app/router.dart` | every page and who may open it. The addresses are in `paths.dart` of the core, because notices lead to them as well |
| `lib/app/` | tabs, the big transitions, notices, the bell, cards for new work |
| `lib/core/edition.dart` | what was settled when the app was built: for which pharmacy, and whether for a store |
| `lib/core/state/` | Riverpod providers for what is on the phone. `reads.dart` is the place to start |
| `lib/core/backend/` | `Backend` and its two versions, `LocalBackend` and `RemoteBackend` |
| `lib/core/theme/` | the colours of each role (`Pal`), sizes and spaces (`Gap`), speeds and curves |
| `lib/core/widgets/` | buttons, fields, sheets, the capsule, everything that moves. `kit.dart` brings all of it with one import |
| `lib/core/art/`, `charts/`, `map/` | drawings, charts and the map. Drawings and charts are made in code. The map loads its streets from the internet and shows a drawn town until they are there. `map_style.dart` says where they come from |
| `lib/core/services/` | what the phone does for the app: notifications, the bell, photos, where it is, sharing, invoices, UPI codes |

Reading goes through providers, changing through commands:

```dart
final order = ref.row(Col.orders, id);         // Null if there is none. Built again only when this order changes.
await ref.read(apiProvider).takeJob(id);       // Throws an AppFault that says why not.
```

Some habits of the code:

- **Screens never keep a copy of a record.** They watch it, so a change on another phone shows at once.
- **Motion has a reason.** It shows where something came from or where it went. When the phone or the settings ask
  for less motion, it is left out, and the page still makes sense.
- **What is held back can be undone.** "Undo" works because the command has not been sent yet. `unsentProvider`
  knows about it, so that signing out does not lose it.

## The server

`server/lib/src`:

| File | What |
| --- | --- |
| `server.dart`, `api.dart` | the requests, see [the protocol](../server/PROTOCOL.md) |
| `shop.dart` | runs one change after the other, writes it down, then tells everybody |
| `journal.dart`, `books.dart` | the folder with the data: a snapshot, and a journal of every change since |
| `live.dart`, `recent.dart` | the live link, and what phones missed while they were away |
| `sessions.dart`, `limits.dart` | who is signed in where, and how often somebody may try |
| `photos.dart` | prescriptions, pictures of products and photos in messages, and who may open them |
| `config.dart` | the settings, all from environment variables |

It makes one change at a time, with everything in memory. That is enough for a pharmacy, and it means that two
people can never sell the same last pack. Passwords, which take a second to check, are worked out next to
that, so that a sign-in keeps nobody waiting. A change counts once it is in the journal on the disk. After a
power cut the server reads the snapshot and the journal, and is where it was.

## The demo

`buildDemoWorld` makes a pharmacy with 45 days of orders, always the same one for the same date and time. The
last hours are not made up but played through the real engine. After that `DemoAutopilot` plays everybody
except you, with the same commands that real people send. So the demo cannot do anything that the real thing
cannot, with two exceptions. Its roads are real ones, looked up beforehand, while a real pharmacy gets an
[estimate](real-pharmacy.md#good-to-know). And customers can add pretend money to their wallet, while a real
pharmacy has no online top-up.

In front of the demo stands a page that says who made it, `lib/features/welcome/made_by.dart`. Nothing of the app is
built before somebody taps "Open the demo", and the people who are played wait for it as well. So nothing rings or asks
out of sight. The app of a pharmacy, and every app for a store, goes without that page.

## Add something new

### A command

1. Write it in the right file of `packages/pharmacy_core/lib/src/engine/`, and put it on the list at the top with
   the roles that may use it. Read every value that comes from the phone as if somebody wanted to do harm.
2. Add a method to `PharmacyApi`.
3. If it changes who sees what, change `viewOf`.
4. Tell the tests about it. Its roles go into `allowed` in `permissions_test.dart`, and a request that works into
   `everyRequest` in the same file. For orders the roles go into `_roles` in `orders_steps_test.dart`, and the
   request into `_everyCommand` in `attack_input_test.dart`. Then let `Crowd` in `support.dart` use the command.
5. Run `dart test` in the core. `attack_input_test.dart` and `access_test.dart` fail as long as a command is
   missing there. For orders, nothing fails if you forget to write down the roles, so check that yourself.

### A field

Add it to the record with a default in `fromJson`. Data on the disk and older apps do not have it.
`server/test/first_version.json.gz` holds a shop as the first version wrote it, and a test makes sure that it
can still be read.

If older apps could no longer cope with a change, raise two numbers together: `protocolVersion` in
`server/lib/src/api.dart` and `_protocol` in `lib/core/backend/remote_backend.dart`. Older apps then ask to be
updated instead of doing something wrong. If only the server's number goes up, the new app is refused as well.

### A page

Add its address to `paths.dart` in the core and its route to `lib/app/router.dart`. The beginning of the
address says who may open the page: `/c` customers, `/s` the shop and admins, `/r` riders, `/a` admins, `/h`
support, `/me` everybody. `Paths.allowed` decides that, and sends everybody away from an address that it does
not know. Only `/privacy` and `/terms` are open to people who have not signed in, too. Build it from what
`lib/core/kit.dart` has. Then add it to a test in `test/shots`, so that somebody sees it in both colours and
with large letters.
