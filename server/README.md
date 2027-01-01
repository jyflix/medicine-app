# The server

One small program that lets many phones share one pharmacy. Customers order, the shop packs, riders
deliver, and everybody sees it at once. The whole shop is kept in one folder on your own machine,
and there is no database to look after.

One server is for one pharmacy. How the app talks to it is written down in
[PROTOCOL.md](PROTOCOL.md).

## What you need

- **A Linux machine that is always on.** The smallest virtual server (VPS) you can rent will do.
  With 1 GB of memory it is good for years, see [How much it can take](#how-much-it-can-take). A
  computer in the shop works too, if your router can pass the ports 80 and 443 on to it.
- **A name for it**, such as `shop.example.com`, that leads to the machine. Customers and riders
  come in over the internet, and there the app insists on a secure connection. Only inside the
  shop's own Wi-Fi may the address be a plain one, such as `http://192.168.1.10:8080`, and an app
  from a store insists there too.
- **An app that belongs to it**. It is told the address when it is built, see
  [Make it yours](../docs/make-it-yours.md#one-pharmacy-or-a-store).
- **Nothing else.** The program is ready to download, and needs no other one. You can also build it
  yourself, with [Dart](https://dart.dev/get-dart) 3.13 or later or with [Docker](#with-docker).

> **The server must run in the shop's own time zone.** Opening hours, delivery times, expiry
> dates, prescriptions and refill reminders all go by its clock. Rented machines are usually set
> to UTC, and a shop in India would then open five and a half hours late. The steps below set the
> time zone, and the server says what time it is each time it starts. Compare that with the clock
> on the wall.

## Have a look first

With Dart on your computer, from the root of the repository:

```sh
cd server
dart pub get
dart run bin/server.dart --demo
```

With the program from [step 1](#1-get-the-program), on Linux:

```sh
./pharmacy-server --demo
```

This is the demo pharmacy. Start the app for it from the root of the repository, with the address of
your computer in the same Wi-Fi:

```sh
flutter run --dart-define=PHARMACY_SERVER=http://192.168.1.10:8080
```

The phone numbers are `55500 00001` for a customer, then `00002` shopkeeper, `00003` rider, `00004`
admin and `00005` support, and the password is always `demo123`. Everybody can know that, so put
nothing real in there and keep the internet out.

People who should see it from somewhere else need a password that nobody else knows. Choose one
before the first start, and use https as in [step 4](#4-put-https-in-front):

```sh
PHARMACY_DEMO_PASSWORD='at least six characters' ./pharmacy-server --demo
```

Unlike in the demo on a phone, nobody is played for you here: somebody has to accept, pack and ride.
What you do stays in the folder `data/demo`. Delete it to begin again.

## Set it up

On a rented machine with Ubuntu or Debian, two lines do it. Let the name lead to the machine first, and then type
them there, with your own name, number and address:

```sh
curl -fsSLO https://raw.githubusercontent.com/jyflix/upchaar/main/server/install.sh
sudo bash install.sh --name "Asha Medicals" --phone "98765 43210" shop.example.com
```

[install.sh](install.sh) gets the program, keeps it running, puts HTTPS in front of it and makes a
[backup](#back-up) every day. At the end it shows the password of the first admin. Then go on with
[step 5](#5-open-the-shop). If you run it again, it never touches what the shop has saved.

If the app goes into the stores, give it two names. The second one is for a pharmacy with invented people, for
[the reviewers](../docs/stores.md#what-the-reviewers-need):

```sh
sudo bash install.sh --name "Asha Medicals" --phone "98765 43210" shop.example.com try.example.com
```

The steps 1 to 4 do the same by hand, on any Linux.

### 1. Get the program

```sh
curl -fLO https://github.com/jyflix/upchaar/releases/latest/download/upchaar-server-linux-x64.tar.gz
tar xzf upchaar-server-linux-x64.tar.gz
cd upchaar-server
```

On an ARM processor, such as that of a Raspberry Pi with a 64-bit system, write `arm64` instead of
`x64`, twice. The program runs on every Linux that is not very old. Alpine is the exception, take
[Docker](#with-docker) there.

Or build it from the code, which takes less than a minute:

```sh
cd server
dart pub get
dart compile exe bin/server.dart -o pharmacy-server
```

Either way you now have one file, `pharmacy-server`.

### 2. Tell it about your shop

Change the time zone, the name and the phone number to yours. `timedatectl list-timezones` shows
all time zones.

```sh
sudo tee /etc/pharmacy.env >/dev/null <<'END'
TZ=Asia/Kolkata
DATA_DIR=/var/lib/pharmacy
# Only Caddy, on this same machine, talks to the server. See step 4.
HOST=127.0.0.1
PHARMACY_BEHIND_PROXY=1
# These two only matter for the very first start.
PHARMACY_SHOP_NAME=My pharmacy
PHARMACY_ADMIN_PHONE=98765 43210
END
```

### 3. Start it, and keep it running

```sh
sudo useradd --system --shell /usr/sbin/nologin pharmacy
sudo install -D pharmacy-server /opt/pharmacy/pharmacy-server
sudo tee /etc/systemd/system/pharmacy.service >/dev/null <<'END'
[Unit]
Description=Pharmacy server
Wants=network-online.target
After=network-online.target

[Service]
User=pharmacy
EnvironmentFile=/etc/pharmacy.env
ExecStart=/opt/pharmacy/pharmacy-server
StateDirectory=pharmacy
StateDirectoryMode=0700
Restart=on-failure
RestartSec=10
# Each phone keeps a connection open.
LimitNOFILE=65536
# Nothing else on this machine is its business.
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
END
sudo systemctl daemon-reload
sudo systemctl enable --now pharmacy
```

A moment later, see what the server has to say:

```sh
sudo journalctl -u pharmacy -o cat -n 20
```

The first time, that includes **the password of the first admin, which is not shown again**. It
also says what time it is in the shop. If that is wrong, correct `TZ` in `/etc/pharmacy.env` and run
`sudo systemctl restart pharmacy`.

### 4. Put HTTPS in front

[Caddy](https://caddyserver.com/docs/install) does this and looks after the certificate by itself.
The ports 80 and 443 have to be open. Put this into `/etc/caddy/Caddyfile`, with your own name:

```caddyfile
shop.example.com {
	reverse_proxy 127.0.0.1:8080
}
```

Then run `sudo systemctl reload caddy`, and open `https://shop.example.com/v1/hello` in a browser.
It should show the name of your shop.

Another proxy will do as well, if it is set up for this:

- It passes on WebSocket upgrades for `/v1/live`, and bodies of at least 6 MB for photos.
- It leaves quiet connections open and passes on what comes in at once. The app gives up on a link
  that brought nothing at all for 45 seconds, and the server makes itself heard every 20.
- It puts the address of the caller at the end of `X-Forwarded-For`.

### 5. Open the shop

Build the app [for `https://shop.example.com`](../docs/make-it-yours.md#one-pharmacy-or-a-store), and
sign in with the phone number and password of the admin. Change the password, and keep the new one in
a safe place. Better still, add a second admin under People. Only another admin can set a new password
for an admin who forgot it, and the settings of the server cannot do it either.

The new shop is closed and has no medicines, and the app leads you through what is left to do.
[Get the shop ready](../docs/real-pharmacy.md#get-the-shop-ready) says what to think of.

## Look after it

`systemctl status pharmacy` shows whether it runs, and `sudo journalctl -u pharmacy` what it said.
There is nothing about your customers in there.

### Back up

This keeps the shop as it was on each of the last 14 days. The server goes on meanwhile. `install.sh` has set it up
already.

```sh
sudo tee /etc/cron.daily/pharmacy-backup >/dev/null <<'END'
#!/bin/sh
set -eu
umask 077
all=/var/backups/pharmacy
to=$all/$(date +%F_%H%M%S)
mkdir -p $all
mkdir $to $to/photos
cd /var/lib/pharmacy
# Now and then the server begins a new file in the middle of this. Then it takes a second try.
cp snapshot-*.jsonl journal-*.jsonl $to || cp snapshot-*.jsonl journal-*.jsonl $to
# The photos come last, so that every photo the rest speaks of is there. A photo never changes,
# so a second name for it on the same disk is enough and takes no room.
find photos -type f ! -name '*.part' -exec cp -l -t $to/photos {} +
find $all -mindepth 1 -maxdepth 1 -mtime +14 -exec rm -r {} +
END
sudo chmod +x /etc/cron.daily/pharmacy-backup
sudo /etc/cron.daily/pharmacy-backup
sudo ls /var/backups/pharmacy
```

A program called cron starts this every day, and some small Linux systems come without it.
`systemctl is-active cron` should say `active` (on Fedora and its relatives it is called `crond`). If it does
not, install the package `cron`, or `cronie` on Fedora. Look again tomorrow whether there is a second folder.

A disk that breaks takes its backups with it. So copy the newest folder to another machine as
well, every week at least. It holds everything about your customers, prescriptions included:
keep it where nobody else can read it.

### Restore

On a new machine, [set the server up](#set-it-up) first. Then run `sudo mkdir -p /var/backups/pharmacy` and copy the
folder of the backup into it. After restoring, the accounts and passwords from the backup count, not the
password that the new server showed. If you set it up by hand, do [Back up](#back-up) there as well.

Take the name of the backup from `sudo ls /var/backups/pharmacy`.

```sh
sudo systemctl stop pharmacy
sudo mv /var/lib/pharmacy /var/lib/pharmacy-before
sudo cp -r /var/backups/pharmacy/2026-12-24_062500 /var/lib/pharmacy
sudo chown -R pharmacy: /var/lib/pharmacy
sudo systemctl start pharmacy
```

Whatever happened after that backup is gone. The phones show the older state as soon as they are
connected again, and whoever signed in after the backup has to do it once more. When all is well,
delete `/var/lib/pharmacy-before`.

### Update

Read [what is new](../CHANGELOG.md). Then `sudo bash install.sh` makes a backup and puts the newest version in place.
By hand, get the new program as in [step 1](#1-get-the-program), and type this:

```sh
sudo /etc/cron.daily/pharmacy-backup
sudo install pharmacy-server /opt/pharmacy/pharmacy-server
sudo systemctl restart pharmacy
```

The phones lose the connection until the server is open again, and find back by themselves. Update
the server first, and then the app on the phones of your team: what is new needs both. An app that
is too old for the server says so, and shows what it had until it is updated.

### When the server refuses to start

It never repairs or throws away anything by itself. `sudo journalctl -u pharmacy -n 20` says what is
wrong. Before you touch the folder, stop the server and make a copy of it all:
`sudo cp -a /var/lib/pharmacy /var/lib/pharmacy-copy`.

| It says | What to do |
|---|---|
| Another server is already using … | It is running already. Stop that one first. |
| Cannot listen for phones: Address already in use. | This server is running already, or another program has the port. Then choose another `PORT`, also in the Caddyfile. `install.sh` does the second part when you run it again. |
| Cannot use …: Permission denied. | `sudo chown -R pharmacy: /var/lib/pharmacy`, or what stands under [With Docker](#with-docker). |
| Cannot use …: No space left on device. | The disk is full. Make room, and the server starts again by itself. Nothing in its folder is damaged. |
| There is no shop yet. … | On the first start, set `PHARMACY_ADMIN_PHONE`. Later, `DATA_DIR` leads to the wrong folder. |
| … has photos, but the shop itself is missing. | Files were deleted or not copied. Restore a backup. |
| snapshot-7.jsonl is damaged, is not complete | If there is a `snapshot` with a lower number, move the damaged one out of the folder and start again. Nothing is lost, because the journals since then are still there. Otherwise restore a backup. |
| journal-7.jsonl is damaged, is missing, continues with change … | Restore a backup. A disk that does this may be about to fail. |
| The snapshot that belongs to … is missing. | Restore a backup. |
| … needs a newer version of this server, … which this version does not know, The saved … cannot be read. | This program does not fit the data. Install the one that ran last, or restore the backup from before the update. |

"The end of journal-7.jsonl was cut off" is no problem. The power went while a change was being
saved, before anybody was told about it, and the server starts without it.

"The disk is almost full, so no more photos are taken" is said while there are still 512 MB left. The
shop goes on, but nobody can send a photo of a prescription until you make room.

"The server stopped, because the disk did not take a change" mostly means that the disk is full.
Make room, and the server is back by itself, mostly within half a minute.

## Settings

| Name | Without it | What it is |
|---|---|---|
| `TZ` | that of the machine | The time zone of the shop, such as `Asia/Kolkata`. |
| `DATA_DIR` | `data` | The folder that holds everything. |
| `HOST` | `0.0.0.0` | Where to listen: `127.0.0.1` only for this machine, `0.0.0.0` for all networks. |
| `PORT` | `8080` | |
| `PHARMACY_BEHIND_PROXY` | `0` | `1` if everybody comes in through a proxy. Leave it at `0` without one, because callers could then make up their address and guess passwords as fast as they like. |
| `PHARMACY_WEB_ORIGIN` | none | The one website that may call the server from a browser, such as `https://app.example.com`. The app does not need it. |
| `PHARMACY_SHOP_NAME` | `My pharmacy` | First start only. Change it in the app later. |
| `PHARMACY_ADMIN_PHONE` | none | First start only, and needed there. |
| `PHARMACY_ADMIN_PASSWORD` | made up and shown once | First start only. |
| `PHARMACY_DEMO_PASSWORD` | `demo123` | First start of the demo only. The password of everybody in it, from 6 to 128 characters. |

The only option is `--demo`. Its data goes into a folder of its own, `demo` inside `DATA_DIR`.

## With Docker

From the root of the repository:

```sh
docker build -f server/Dockerfile -t pharmacy-server .
docker run -d --name pharmacy --restart unless-stopped --network host --ulimit nofile=65536 \
  -v pharmacy-data:/data -e TZ=Asia/Kolkata -e HOST=127.0.0.1 -e PHARMACY_BEHIND_PROXY=1 \
  -e PHARMACY_ADMIN_PHONE=9876543210 pharmacy-server
docker logs pharmacy
```

Step 4 and 5 are the same as above. The data is in the volume `pharmacy-data`. For the backup, use
the folder that `docker volume inspect -f '{{.Mountpoint}}' pharmacy-data` shows, in place of
`/var/lib/pharmacy`. To update, make a backup, get the new code with `git pull`, and build again. Then run
`docker rm -f pharmacy`, and the same `docker run` as before.

There is no user `pharmacy` here. In the container the program is user 10001, and the data has to
belong to that number. So this is how to restore a backup:

```sh
docker stop pharmacy
data=$(docker volume inspect -f '{{.Mountpoint}}' pharmacy-data)
sudo mv "$data" "$data-before"
sudo cp -r /var/backups/pharmacy/2026-12-24_062500 "$data"
sudo chown -R 10001:10001 "$data"
docker start pharmacy
```

## How much it can take

The server is one process on one machine. It keeps the whole shop in memory and never throws an
old order away, so what counts is how much has happened. Measured on a machine with four
processors, which had other work to do as well:

| | 450 orders | A year with 50 orders a day, 2,000 customers | Five years, 6,000 customers |
|---|---|---|---|
| Memory | 75 MB | 260 MB | 700 MB |
| Time to start | 0.1 seconds | 3 seconds | 15 seconds |
| What a staff phone loads when it signs in | 0.1 MB | 1.3 MB | 1.4 MB |
| Longest wait for others meanwhile | 0.1 seconds | 0.4 seconds | 0.5 seconds |
| Disk space with 14 backups, without the photos | up to 0.5 GB | up to 2 GB | up to 8 GB |

The disk space is worked out from the size of the files.

The phones of staff and riders keep only the last 100 days of finished work, and the server looks
older orders up when somebody wants to see them. A phone that was away for a while only gets what
changed. After the server was started again, each phone loads everything once more.

While the machine is down, phones show what they had last and cannot order. There is no second
machine that takes over, so choose one that you can rely on, and keep your backups elsewhere.

## For developers

`dart test` runs the tests in about a minute. They only talk to servers on the same machine.
`test/first_version.json.gz` is what the first version left on the disk and on the phones, and every
later one has to go on from there. The tests of the app have a stand-in for the server, except
`test/remote/real_server_test.dart`, which starts this one.
