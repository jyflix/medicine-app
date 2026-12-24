# Protocol, version 1

How the app and the server of a pharmacy talk to each other. The types that both use, and all the
rules, are in `packages/pillion_core`.

The address of a server looks like `https://shop.example.com` or `http://192.168.1.10:8080`. Bodies
are JSON in UTF-8, except for photos. Amounts of money are whole paise, and times are milliseconds
since 1970 in UTC.

## Requests

| Request | Takes | Answers |
|---|---|---|
| `GET /v1/hello` | | `{"app": "pillion", "protocol": 1, "name": "My pharmacy", "open": true}` |
| `POST /v1/signin` | `{"login": …, "password": …}`, where the login is a phone number or an email address | `{"userId": …, "role": …, "token": …}` |
| `POST /v1/signup` | A `SignUp`: `name`, `phone`, `password`, and if wanted `email`, `role`, `vehicle`, `plate`, `licenceNo`, `referralCode` | The same as signing in |
| `POST /v1/signout` | | `{}`, and the token stops working |
| `POST /v1/call/<method>` | The arguments of the method | `{"result": …, "seq": 123}` |
| `POST /v1/photos` | The bytes of a JPEG, PNG or WebP picture | `{"id": "pic_…"}` |
| `GET /v1/photos/<id>` | | The bytes of the picture |
| `GET /v1/live` | A WebSocket upgrade | See [The live link](#the-live-link) |

Signing out, calls and photos need the token, as `Authorization: Bearer <token>`. A token works for
60 days after it was last used. A person can be signed in on 10 devices, and one more signs out the
one that was not used for the longest time. Signing out, being blocked, deleting the account, and a
new password all end sessions. Only the device on which someone changes their own password stays
signed in.

`protocol` goes up when an older app could no longer cope. An app refuses a number that is higher
than the one it knows.

## Calls

The methods are the commands of `Engine`, and `Engine.permissions` lists them with the roles that
may use them. A call either succeeds completely or changes nothing.

`seq` counts the changes of the whole shop. It goes on after a restart. A call that changed nothing
answers with the number of the latest change.

A call can carry an `Idempotency-Key`, any random text of 1 to 100 characters. When the same person
sends the same key again within 10 minutes, they get the first answer and nothing happens twice,
even if the first call is still running or the server was started again since. So a phone that did
not hear back sends the same call with the same key. A refusal by the rules is repeated as well. The
errors 401, 429 and 500 are not, because another try may work. The same key for another method is
refused with 400.

## The live link

1. The phone opens the WebSocket and sends `{"token": "…"}` within 5 seconds. It never sends
   anything else.
2. The server answers with everything that this person may see:
   `{"seq": 120, "delta": {"reset": true, "puts": {"orders": […], …}, "removes": {}}}`
3. From then on, it sends every change that this person may see:
   `{"seq": 123, "delta": {"puts": {"orders": […]}, "removes": {"addresses": ["adr_…"]}}}`

`puts` has whole records by kind, new ones as well as changed ones, and `removes` has the ids of
those that are gone. The kinds are the names in `Col`. An app skips the ones it does not know.

- **After a call**, the live links of the caller always get a message with the `seq` of that call or
  a later one. If there was nothing to see, it has no `delta`. So a call is over for the app when
  its live link has reached that `seq`. It waits 2 seconds at most and then goes on without.
- **`reset` means: forget everything and start from this.** It comes first on every link, and again
  when somebody may suddenly see much more, such as staff who were just approved.
- **`seq` never goes down on one link**, and it skips numbers, because not every change is for
  everybody. On the next link it can be lower than before, when a backup was restored. So take it
  from the first message each time.
- Nobody is told about a change before it is safe on the disk.

The server sends a ping at least every 20 seconds, and hangs up when nothing came back for 80. The
app takes a link for dead when nothing at all came in for 45 seconds.

| Closed with | Why | What the app does |
|---|---|---|
| 4401 | The token is not valid, or the session is over | Signs out |
| 4403 | The account is blocked | Says so, and forgets the data of the shop |
| 4408 | No token came within 5 seconds | Connects again |
| 1001 | The server is being stopped | Connects again |
| 1008 | The phone sent more than its token, or the person has more than 10 links, which closes the oldest | Connects again |
| 1011 | The server made a mistake | Connects again |
| Nothing | The network failed, or the phone was too slow and more than about 1 MB was waiting for it | Connects again |

Pauses between tries should grow, with a bit of chance in them, so that not all phones come back in
the same second.

## Photos

A photo has at most 6 MB. What counts is what is in it, not what it is called. It never changes, so
an app needs to fetch it only once.

First comes the photo and then the call that uses its id, for example to add a prescription. Until
then only the person who sent it can open it, and after a day without use it is deleted. Once it is
used, it is for everybody who may see that record: a prescription for its owner and the
shopkeepers, a chat message for the people in that chat, and a product for anyone who is signed in.
For everybody else it is 404, the same as a photo that does not exist. An id that someone may not
open is also refused in a call.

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

An answer without `code` is not from this server but from something in between. 502, for example,
is what a proxy says while the server is stopped.

## Limits

People who use the app should not meet any of these.

| What | How much |
|---|---|
| Sign-ins with a wrong password, for each account | 6 at once, then a wait after each one that doubles from 2 seconds to 15 minutes. The right password or a quiet hour clears it |
| The same for each network address | 31 at once, then the same wait |
| New accounts for each address | 20 at once, then one every 3 minutes |
| Wrong pickup or door codes, for each person and order | 5 within 15 minutes, then a wait until the first of them is 15 minutes old |
| Calls for each device | 120 at once, then 4 a second |
| Rider positions (`moveRider`) for each device | 30 at once, then 2 a second |
| Calls that check or set a password, for each person | 20 at once, then one a minute |
| Photos sent, for each person | 30 at once, then one a minute |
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
  with `PILLION_BEHIND_PROXY=1` that it may believe that.

## From a browser

Only pages of the website in `PILLION_WEB_ORIGIN` may call the server. Everybody else's get no CORS
headers.
