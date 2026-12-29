# Protocol, version 1

How the app and the server of a pharmacy talk to each other. The types that both use, and all the
rules, are in `packages/pharmacy_core`.

The address of a server looks like `https://shop.example.com` or `http://192.168.1.10:8080`. Bodies
are JSON in UTF-8, except for photos. Amounts of money are whole paise, and times are milliseconds
since 1970 in UTC.

## Requests

| Request | Takes | Answers |
|---|---|---|
| `GET /v1/hello` | | `{"app": "medicine-app", "protocol": 1, "name": "My pharmacy", "open": true}`, and `"privacy": "https://…"` as well if the shop has a privacy policy on the web, which the app then shows instead of its own |
| `POST /v1/signin` | `{"login": …, "password": …}`, where the login is a phone number or an email address | `{"userId": …, "role": …, "token": …}` |
| `POST /v1/signup` | A `SignUp`: `name`, `phone`, `password`, and if wanted `email`, `role`, `vehicle`, `plate`, `licenceNo`, `referralCode`, `acceptsTerms`. That last one is the yes to the terms of use and the privacy policy. With `false` nobody gets an account. Apps from before the question leave it out | The same as signing in |
| `POST /v1/signout` | | `{}`, and the token stops working |
| `POST /v1/call/<method>` | The arguments of the method | `{"result": …, "seq": 123}` |
| `POST /v1/photos` | The bytes of a JPEG, PNG or WebP picture | `{"id": "pic_…"}` |
| `GET /v1/photos/<id>` | | The bytes of the picture |
| `GET /v1/live` | A WebSocket upgrade | See [The live link](#the-live-link) |

Signing out, calls and photos need the token, as `Authorization: Bearer <token>`. A token works for
60 days after it was last used. A person can be signed in on 10 devices, and one more signs out the
one that was not used for the longest time. Signing out, deleting the account and a new password
end sessions. Only the device on which someone changes their own password stays signed in.

Somebody who waits for approval or was blocked can stay signed in and connected. They see the
details of the shop, their own profile, and their medicine reminders with the doses taken, but
nothing else. Customers keep their notices as well, everybody else only those about their account
and those sent to a whole team. Whoever waits can change their profile, vehicle and password, tidy
up their notices, delete the account, and send and open [photos](#photos). Whoever is blocked can
only sign out or delete the account, and not sign in again. Every other request is refused with 403.

`protocol` goes up when an older app could no longer cope. That is also so when a field can have a
value that is new, such as another way to pay, because an app cannot read a record with a name that
it does not know. An app refuses a number that is higher than the one it knows: when somebody adds
the shop, and on every live link.

## Calls

The methods are the commands of `Engine`, and `Engine.permissions` lists them with the roles that
may use them. `PharmacyApi` in
[`api.dart`](../packages/pharmacy_core/lib/src/api.dart) shows the arguments of each one and what it
answers. A call either succeeds completely or changes nothing.

`seq` counts the changes of the whole shop. It goes on after a restart. A call that changed nothing
answers with the number of the latest change.

A call can carry an `Idempotency-Key`, any random text of 1 to 100 characters. When the same person
sends the same key again within 10 minutes, they get the first answer and nothing happens twice,
even if the first call is still running or the server was started again since. So a phone that did
not hear back sends the same call with the same key. A refusal by the rules is repeated as well. The
errors 401, 429 and 500 are not, because another try may work. The same key for another method is
refused with 400.

Three calls only look something up. `pastOrders` has the orders that were finished between two
moments, 32 days apart at most, and with `refunds` also older ones that money went back for in that
time. `whoGotBatch` has everybody who was handed packs of one batch and has not brought all of them
back, however long ago that was. `addressesOf` has the places of one customer, for whoever takes
their order by phone, and none until the shop has sent `confirmNumber` for that account. Such answers
can be megabytes, so they are not kept, and with the same key the server simply looks again.

Long answers are packed with gzip if the phone accepts that. Photos are not, because it would not
make them any smaller.

## The live link

1. The phone opens the WebSocket and sends its only message within 5 seconds:
   `{"token": "…"}`, or `{"token": "…", "run": "…", "seq": 118}` if it still has what it got from
   this server. `seq` is from the last message that it took in, and `run` from the first one of
   that link.
2. The server answers with everything that this person may see:
   `{"seq": 120, "run": "…", "protocol": 1, "delta": {"reset": true, "puts": {…}, "removes": {}}}`
   Or, if it can, only with what changed since 118:
   `{"seq": 120, "run": "…", "protocol": 1, "delta": {"puts": {"orders": […]}, "removes": {}}}`
   Without `reset` the phone keeps what it has. If nothing changed for it, there is no `delta`.
   `protocol` is in this message in every version, whatever becomes of the rest. If it is too high,
   the app takes in nothing, asks for its update, and goes on showing what it has. It does not send
   any calls, and connects again only when somebody opens it the next time.
3. From then on, it sends every change that this person may see:
   `{"seq": 123, "delta": {"puts": {"orders": […]}, "removes": {"addresses": ["adr_…"]}}}`

`puts` has whole records by kind, new ones as well as changed ones, and `removes` has the ids of
those that are gone. Whatever is in a record but not for this person is left out or empty: only the
shop knows what it paid for its goods, and only the customer has the code for the door, unless they
ordered by phone and the shop has to tell them.

The kinds are the names in `Col`. An app skips kinds and fields that it does not know, but keeps
them in its copy. After its next update it may need them, and they are not sent again.

- **After a call**, the live links of the caller always get a message with the `seq` of that call or
  a later one. If there was nothing to see, it has no `delta`. So a call is over for the app when
  its live link has reached that `seq`. It waits 2 seconds at most and then goes on without.
- **`reset` means: forget everything and start from this.** It can also come later on a link, when
  a few changes would not do: somebody was just approved, blocked or unblocked, or a money entry
  changed that the phone has only as part of a sum.
- **`seq` never goes down on one link**, and it skips numbers, because not every change is for
  everybody. Whoever has taken in a message has everything up to its `seq`.
- **`run` is made up each time the server starts.** So after a restart, and also after a backup was
  restored, everything comes again and `seq` may be lower than before. It also comes again if the
  phone missed too much: the server remembers which records changed since it started, but only the
  latest 15,000 or more of them. A phone cannot know beforehand, so it has to look for `reset`.
- Nobody is told about a change before it is safe on the disk. The one exception is the position of a
  rider (`moveRider`), which comes every few seconds. After a power cut the last ones may be missing.

Messages are packed if the phone offers `permessage-deflate`.

### What everything means

Customers get all that is theirs. For staff and riders, years of it would be too much for a phone.
So whatever was finished more than 100 days ago is left out: orders, order chats, tickets,
prescriptions, what came from wholesalers, counts of the drawer, and entries in the log and for
money. To keep the balances right, one entry for each person and kind is the sum of the money
entries that are left out. Its title is "Carried forward", and its `id` is something like
`led_before_usr_1_cash`. Shopkeepers, admins and support can look up older orders with `pastOrders`.
Riders cannot.

If something old changes later, it is sent like any other change. What becomes old while a phone
has it stays there. To be rid of it, the phone leaves out `run` and `seq` now and then.

The shop opens, closes and delivers by its own clock. `utcOffset` in its settings says how many
minutes that clock is ahead of UTC, so that a phone in another time zone offers times that the shop
accepts. Days off are sent as their first moment in the shop. When the clock there is put forward
or back, the settings are sent again within a minute.

### When the link ends

The server sends a ping at least every 20 seconds, and hangs up when nothing came back for 80. The
app takes a link for dead when nothing at all came in for 45 seconds.

| Closed with | Why | What the app does |
|---|---|---|
| 4401 | The token is not valid, or the session is over | Signs out |
| 4408 | No token came within 5 seconds | Connects again |
| 1001 | The server is being stopped | Connects again |
| 1008 | The phone sent a second message, or the person has more than 10 links, which closes the oldest | Connects again |
| 1011 | The server made a mistake | Connects again |
| Nothing | The network failed, the phone was too slow and more than about 1 MB was waiting for it, or the phone sent more than 4 KB within 20 seconds | Connects again |

Pauses between tries should grow, with a bit of chance in them, so that not all phones come back in
the same second.

## Photos

A photo has at most 6 MB. What counts is what is in it, not what it is called. It never changes, so
an app needs to fetch it only once.

First comes the photo and then the call that uses its id, for example to add a prescription. Until
then only the person who sent it can open it. After a day without use it is deleted, or earlier
when there are [too many](#limits) of them. Once it is used, it is for everybody who may see that
record: a prescription for its owner and the shopkeepers, and a chat message for whoever can open
that chat. For everybody else it is 404, the same as a photo that does not exist. An id that someone
may not open is also refused in a call. The pictures of products are no secret: everybody who is
signed in can open them.

While less than 512 MB are free on the disk of the server, it takes no photos. What is left is for
the shop itself, which would have to stop without any room.

## Errors

`{"code": "out-of-stock", "message": "…"}` is an `AppFault`. The message is written for the person
who uses the app.

| Status | Code | |
|---|---|---|
| 400 | `bad-input` | Something is missing or not possible |
| 401 | `signed-out` | The token is not valid any more |
| 403 | `denied`, `blocked`, `pending` | Not with this role, a blocked account, or one that waits for approval |
| 404 | `not-found`, `unknown` | No such record, photo, method or path |
| 409 | All others, such as `bad-login`, `price-changed` or `bad-code` | A rule of the shop said no |
| 413 | `too-large` | |
| 429 | `slow-down` | Try again after the seconds in `Retry-After` |
| 500 | `server` | The reason is only in the log of the server |
| 507 | `no-room` | There is no room for more photos |

An answer without `code` is not from this server but from something in between. 502, for example,
is what a proxy says while the server is stopped.

## Limits

People who use the app should not meet any of these.

| What | How much |
|---|---|
| Sign-ins with a wrong password, for each account | 6 at once, then a wait after each one that doubles from 2 seconds to 15 minutes. During the wait the right password is refused too. After it, the right password clears the count, and so does a quiet hour |
| The same for each network address | 31 at once, then the same wait |
| New accounts for each address | 20 at once, then one every 3 minutes |
| Wrong pickup or door codes, for each person and order | 5 within 15 minutes, then a wait until the first of them is 15 minutes old |
| Calls for each device | 120 at once, then 4 a second |
| Rider positions (`moveRider`) for each device | 30 at once, then 2 a second |
| Calls that check or set a password, for each person | 20 at once, then one a minute |
| Passwords that wait to be checked or set, for everybody together | 6 for each processor that works on them, which are all but one. Whoever comes after that is asked to try again in 5 seconds |
| Photos sent, for each person | 30 at once, then one a minute |
| Photos that nothing uses | 20 of each person and 200 of everybody. One more deletes the oldest |
| Photos fetched, for each device | 300 at once, then 10 a second |
| Live links opened, for each address | 60 at once, then 2 a second |
| Live links open at a time, for each person | 10 |
| Size of a request | 8 KB to sign in or up, 256 KB for a call, 6 MB for a photo |
| Time for a request and its answer | 2 minutes |

An unknown account is answered just like a wrong password, and takes as long.

## Behind a proxy

A reverse proxy in front of the server

- must pass on WebSocket upgrades for `/v1/live`,
- must take bodies of at least 6 MB,
- must not cut or hold back a quiet live link: the app takes it for dead after 45 seconds without
  any incoming bytes, so the pings have to come through,
- must put the address of the caller at the end of `X-Forwarded-For`, and the server must be told
  with `PHARMACY_BEHIND_PROXY=1` that it may believe that.

## From a browser

Only pages of the website in `PHARMACY_WEB_ORIGIN` may read what the server answers. Pages of others
get no CORS headers, so the browser keeps the answers from them. The live link does not look at where
a page comes from. It asks for a token, like everything else.
