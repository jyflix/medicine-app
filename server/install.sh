#!/usr/bin/env bash
# Sets up the server of a pharmacy on a rented machine with Ubuntu or Debian: the program, HTTPS in front
# of it, and a backup every day. Run it on that machine, with the name that leads to it:
#
#   curl -fsSLO https://raw.githubusercontent.com/jyflix/upchaar/main/server/install.sh
#   sudo bash install.sh --name "Asha Medicals" --phone "98765 43210" shop.example.com
#
# With a second name it also sets up a pharmacy full of invented people, for those who check the app for
# Google Play and the App Store:
#
#   sudo bash install.sh --name "Asha Medicals" --phone "98765 43210" shop.example.com try.example.com
#
#   --name      What the pharmacy is called. Only counts the first time, later it is changed in the app.
#   --phone     The mobile number that the first admin signs in with. Only counts the first time.
#   --timezone  Where the pharmacy is, Asia/Kolkata if nothing else is said.
#   --program   Takes this file instead of the newest upchaar-server-linux-….tar.gz from GitHub.
#
# It can run as often as you like, and never touches what the pharmacy has saved. This updates the server:
#
#   sudo bash install.sh
#
# README.md, in the same folder of the repository, does all this by hand and explains it.
set -euo pipefail
# Whatever is usual in this window, only root may change what is made here.
umask 022

releases=https://github.com/jyflix/upchaar/releases/latest/download
env_file=/etc/pharmacy.env
review_file=/etc/pharmacy-review.env
sites=/etc/caddy/pharmacy.caddy

trap 'printf "\n%s\n" "That did not work. The reason stands above. Nothing breaks if you run the same command once more." >&2' ERR

# Ends with the reason and the way out, one line for each argument.
stop() {
  printf '%s\n' "$@" >&2
  exit 1
}

say() {
  printf '\n%s\n' "$*"
}

# Runs a program that talks a lot. What it says is only shown when it fails.
quietly() {
  local words
  words="$("$@" 2>&1)" || {
    printf '%s\n' "$words" >&2
    return 1
  }
}

# ── What was asked for ────────────────────────────────────────────────────────────────────────────

name='' phone='' timezone='' program=''
addresses=()
while [ $# -gt 0 ]; do
  case "$1" in
    --name | --phone | --timezone | --program)
      [ $# -gt 1 ] || stop "Something has to follow $1."
      printf -v "${1#--}" '%s' "$2"
      shift 2
      ;;
    -h | --help)
      sed -n '2,/^set /s/^# \{0,1\}//p' "$0"
      exit
      ;;
    -*) stop "There is no option $1. \"bash install.sh --help\" shows the ones there are." ;;
    *)
      # People copy addresses out of a browser, and then there is more around the name.
      address="$(tr '[:upper:]' '[:lower:]' <<< "$1" | sed -E 's#^[a-z]+://##; s#/.*$##; s#\.$##')"
      grep -Eqx '([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?' <<< "$address" ||
        stop "\"$1\" is no name for a server. It has to look like shop.example.com."
      addresses+=("$address")
      shift
      ;;
  esac
done
[ "${#addresses[@]}" -le 2 ] || stop "Two names are enough: one for the pharmacy, one for the reviewers."
# Names from an earlier time stay.
known() {
  sed -n "s/^# $1: //p" "$sites" 2> /dev/null || true
}
shop="${addresses[0]:-$(known 'The pharmacy')}"
review="${addresses[1]:-$(known 'For the reviewers')}"
[ -n "$shop" ] || stop "Which name leads to this machine? For example:" \
  "  sudo bash install.sh --name \"Asha Medicals\" --phone \"98765 43210\" shop.example.com"
[ "$shop" != "$review" ] || stop "The pharmacy and the reviewers need two different names."
addresses=("$shop" ${review:+"$review"})
for value in "$name" "$phone" "$timezone"; do
  case "$value" in *[\"\\\`\$]* | *$'\n'*) stop "Please leave out these characters: \" \\ \` \$" ;; esac
done

[ -z "$program" ] || [ -f "$program" ] || stop "There is no file $program."

# ── What this machine is ──────────────────────────────────────────────────────────────────────────

[ "$(id -u)" = 0 ] || stop "This has to change the system. Start it again with sudo in front."
if [ ! -d /run/systemd/system ] || ! command -v apt-get > /dev/null; then
  stop "This only knows Ubuntu and Debian. For any other Linux follow README.md, which does it by hand:" \
    "  https://github.com/jyflix/upchaar/blob/main/server/README.md"
fi
case "$(uname -m)" in
  x86_64) arch=x64 ;;
  aarch64) arch=arm64 ;;
  *) stop "The program is only there for x64 and arm64, and this machine is $(uname -m)." ;;
esac

# What stands in the files from an earlier time stays, except for a time zone that is named again. This
# finds the setting $1 in the file $2, or takes $3.
kept() {
  local value
  value="$(sed -n "s/^$1=//p" "$2" 2> /dev/null || true)"
  echo "${value:-$3}"
}
given="$timezone"
timezone="${timezone:-$(kept TZ "$env_file" Asia/Kolkata)}"
# README.md says to choose another port there when some other program has it.
shop_port="$(kept PORT "$env_file" 8080)"
review_port="$(kept PORT "$review_file" 8081)"
[ -e "/usr/share/zoneinfo/$timezone" ] || ! [ -d /usr/share/zoneinfo ] ||
  stop "There is no time zone \"$timezone\". \"timedatectl list-timezones\" shows all of them."
# Name and number only count until the pharmacy exists. Up to then, a new command corrects the last one.
data="$(kept DATA_DIR "$env_file" /var/lib/pharmacy)"
is_new=''
if [ ! -e "$env_file" ] || { [ -n "$name$phone" ] && ! compgen -G "$data/snapshot-*.jsonl" > /dev/null; }; then
  is_new=yes
  [ -n "$name" ] || stop "What is the pharmacy called? Add it, with your own name:" "  --name \"Asha Medicals\""
  digits="$(tr -cd '0-9' <<< "$phone" | sed -E 's/^(91|0)([6-9][0-9]{9})$/\2/')"
  [ "${#digits}" = 10 ] || stop "Which mobile number will you sign in with? It has ten digits:" \
    "  --phone \"98765 43210\""
fi

# ── Programs ──────────────────────────────────────────────────────────────────────────────────────

for port in 80 443; do
  other="$(ss -Hltnp "sport = :$port" 2> /dev/null | sed -nE 's/.*users:\(\("([^"]+)".*/\1/p' | grep -vx caddy | head -n 1 || true)"
  [ -z "$other" ] || stop "The program \"$other\" has port $port, and HTTPS needs it. Take a machine of its own for the pharmacy."
done

say "Getting the programs. This takes a minute or two."
export DEBIAN_FRONTEND=noninteractive
# A new machine updates itself when it is first switched on, and nothing else can be installed meanwhile.
apt_get() {
  local words i
  for ((i = 0; i < 60; i++)); do
    words="$(apt-get -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold "$@" 2>&1)" && return
    case "$words" in
      *[Cc]'ould not get lock'* | *'nable to acquire'*) sleep 5 ;;
      *) break ;;
    esac
  done
  printf '%s\n' "$words" >&2
  return 1
}
apt_get update
apt_get install --yes --no-install-recommends ca-certificates cron curl gnupg tzdata
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# What https://caddyserver.com/docs/install says.
newest_caddy() {
  local from=https://dl.cloudsmith.io/public/caddy/stable key=/usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -fsSL --retry 3 "$from/gpg.key" -o "$work/caddy.key" &&
    curl -fsSL --retry 3 "$from/debian.deb.txt" -o "$caddy_source" &&
    gpg --dearmor --yes -o "$key" "$work/caddy.key" &&
    chmod 644 "$key" "$caddy_source" &&
    apt_get update &&
    apt_get install --yes caddy
}
if ! command -v caddy > /dev/null; then
  caddy_source=/etc/apt/sources.list.d/caddy-stable.list
  # When that website does not answer, the older one that comes with the system does as well.
  newest_caddy || {
    rm -f "$caddy_source"
    apt_get update
    apt_get install --yes caddy
  }
else
  # It faces the internet, and no system updates a program by itself that comes from another website.
  apt_get install --yes --only-upgrade caddy
fi

if [ -n "$program" ]; then
  packed="$program"
else
  packed="$work/upchaar-server-linux-$arch.tar.gz"
  curl -fsSL --retry 3 "$releases/${packed##*/}" -o "$packed"
  curl -fsSL --retry 3 "$releases/SHA256SUMS.txt" -o "$work/SHA256SUMS.txt"
  (cd "$work" && sha256sum --check --quiet --ignore-missing SHA256SUMS.txt) ||
    stop "The download is damaged. Start this again."
fi
tar -xzf "$packed" -C "$work" --strip-components 1

# ── The pharmacy ──────────────────────────────────────────────────────────────────────────────────

say "Setting up the pharmacy."
id pharmacy > /dev/null 2>&1 || useradd --system --shell /usr/sbin/nologin pharmacy
if compgen -G "$data/snapshot-*.jsonl" > /dev/null && [ -x /etc/cron.daily/pharmacy-backup ]; then
  # Before an update, so that there is a way back.
  quietly /etc/cron.daily/pharmacy-backup
fi
install -D "$work/pharmacy-server" /opt/pharmacy/pharmacy-server

if [ -n "$given" ]; then
  for file in "$env_file" "$review_file"; do
    [ ! -e "$file" ] || sed -i "s#^TZ=.*#TZ=$timezone#" "$file"
  done
fi
if [ -n "$is_new" ]; then
  cat > "$env_file" << END
TZ=$timezone
DATA_DIR=/var/lib/pharmacy
# Only Caddy, on this same machine, talks to the server.
HOST=127.0.0.1
PORT=$shop_port
PHARMACY_BEHIND_PROXY=1
# These two only matter for the very first start.
PHARMACY_SHOP_NAME="$name"
PHARMACY_ADMIN_PHONE=$digits
END
fi

# A service that runs the program. $1 is its name, $2 what it is, $3 its settings, $4 what is added to
# the command.
service() {
  cat > "/etc/systemd/system/$1.service" << END
[Unit]
Description=$2
Wants=network-online.target
After=network-online.target

[Service]
User=pharmacy
EnvironmentFile=$3
ExecStart=/opt/pharmacy/pharmacy-server$4
StateDirectory=$1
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
}
service pharmacy 'Pharmacy server' "$env_file" ''

cat > /etc/cron.daily/pharmacy-backup << 'END'
#!/bin/sh
# Keeps the shop as it was on each of the last 14 days. server/README.md says how to restore it.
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
chmod +x /etc/cron.daily/pharmacy-backup

# ── The pharmacy for the reviewers ────────────────────────────────────────────────────────────────

if [ -n "$review" ]; then
  if [ ! -e "$review_file" ]; then
    # Without the letters and digits that look alike, because people type this on a phone.
    password="$(LC_ALL=C tr -dc 'abcdefghjkmnpqrstuvwxyz23456789' < /dev/urandom | head -c 10 || true)"
    (
      umask 077
      cat > "$review_file" << END
TZ=$timezone
DATA_DIR=/var/lib/pharmacy-review
HOST=127.0.0.1
PORT=$review_port
PHARMACY_BEHIND_PROXY=1
PHARMACY_DEMO_PASSWORD=$password
END
    )
  fi
  service pharmacy-review 'Pharmacy with invented people, for the reviewers' "$review_file" ' --demo'
  cat > /etc/cron.daily/pharmacy-review << 'END'
#!/bin/sh
# Lets the pharmacy for the reviewers start afresh, so that each of them finds the same people and orders.
systemctl stop pharmacy-review
rm -rf /var/lib/pharmacy-review/demo
systemctl start pharmacy-review
END
  chmod +x /etc/cron.daily/pharmacy-review
fi

# ── HTTPS ─────────────────────────────────────────────────────────────────────────────────────────

touch /etc/caddy/Caddyfile
# Caddy refuses a name that is there twice, so one that stands in the Caddyfile already is left out here.
site() {
  grep -qwF "$1" /etc/caddy/Caddyfile || printf '%s {\n\treverse_proxy 127.0.0.1:%s\n}\n' "$1" "$2"
}
{
  echo "# install.sh has written this, and looks here for the names when it runs again."
  echo "# The pharmacy: $shop"
  [ -z "$review" ] || echo "# For the reviewers: $review"
  site "$shop" "$shop_port"
  [ -z "$review" ] || site "$review" "$review_port"
} > "$sites"
grep -qxF "import $sites" /etc/caddy/Caddyfile || printf '\nimport %s\n' "$sites" >> /etc/caddy/Caddyfile
quietly caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile

if command -v ufw > /dev/null && ufw status | grep '^Status: active' > /dev/null; then
  quietly ufw allow 80/tcp
  quietly ufw allow 443
elif command -v iptables > /dev/null && iptables -S INPUT 2> /dev/null | grep -e '-j REJECT' > /dev/null; then
  # Ubuntu at Oracle has rules of its own, without ufw, that refuse everything but SSH.
  for port in 80 443; do
    iptables -C INPUT -p tcp --dport "$port" -j ACCEPT 2> /dev/null ||
      quietly iptables -I INPUT -p tcp --dport "$port" -j ACCEPT
  done
  ! command -v netfilter-persistent > /dev/null || quietly netfilter-persistent save
fi

say "Starting everything."
systemctl daemon-reload
services=(pharmacy)
[ -z "$review" ] || services+=(pharmacy-review)
quietly systemctl enable caddy "${services[@]}"
# This one starts the backups.
quietly systemctl enable --now cron
systemctl restart "${services[@]}"
# Caddy waits longer and longer after a name did not lead here. When it starts anew, it asks at once.
asked="$(date +%s)"
if ! systemctl restart caddy; then
  journalctl -u caddy -o cat -n 20 --no-pager >&2 || true
  stop "" "Caddy did not start, and without it there is no HTTPS. The reason stands above."
fi

# ── Does it work? ─────────────────────────────────────────────────────────────────────────────────

# Waits until the address $1 answers like a pharmacy, for about $2 seconds. What follows is for curl.
answers() {
  local end=$((SECONDS + $2))
  until curl "${trust[@]}" "${@:3}" -fsS --max-time 5 "$1/v1/hello" 2> /dev/null | grep '"app"' > /dev/null; do
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep 2
  done
}

# The numbers that the name $1 leads to. Asks the world first, because a machine that has this name itself
# takes it for its own.
leads() {
  local answer
  if answer="$(curl -fsS --max-time 10 "https://dns.google/resolve?type=A&name=$1" 2> /dev/null)"; then
    grep -oE '"data": ?"[0-9.]+"' <<< "$answer" | tr -cd '0-9.\n'
  else
    getent ahostsv4 "$1" | awk '{print $1}'
  fi
}

trust=(--proto '=http,https')
ports=("$shop_port")
[ -z "$review" ] || ports+=("$review_port")
for port in "${ports[@]}"; do
  if ! answers "http://127.0.0.1:$port" 60; then
    unit=pharmacy
    [ "$port" = "$shop_port" ] || unit=pharmacy-review
    journalctl -u "$unit" -o cat -n 20 --no-pager >&2 || true
    stop "" "The server did not start. The reason stands above, and README.md says what helps:" \
      "  https://github.com/jyflix/upchaar/blob/main/server/README.md#when-the-server-refuses-to-start"
  fi
done

here="$(curl -4 -fsS --max-time 10 https://checkip.amazonaws.com 2> /dev/null || hostname -I | awk '{print $1}')"
# Caddy makes its own certificate for a name that only exists on this machine, to try things out.
case "$shop" in
  *.localhost)
    here=127.0.0.1
    trust+=(--cacert /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt)
    ;;
esac
elsewhere=()
closed=()
late=()
say "Waiting for the certificate. This can take two minutes."
for address in "${addresses[@]}"; do
  there="$(leads "$address" || true)"
  known='' patience=20
  if grep -xF "$here" <<< "$there" > /dev/null; then known=yes patience=90; fi
  others="$(grep -vxF -e "$here" -e '' <<< "$there" || true)"
  if answers "https://$address" 4; then
    # A name can also lead here in a roundabout way, and then it has other numbers.
    [ -n "$known" ] || others=''
  # The world, and this machine too, can remember for hours that there was no such name. Let's Encrypt asks
  # afresh, so a certificate is proof enough.
  elif ! answers "https://$address" "$patience" --resolve "$address:443:$here"; then
    if [ -n "$known" ]; then closed+=("$address"); else elsewhere+=("$address"); fi
    continue
  fi
  [ -z "$others" ] || late+=("$address")
done

# ── What to keep ──────────────────────────────────────────────────────────────────────────────────

line='────────────────────────────────────────────────────────────'
printf '\n%s\n' "$line"
echo "The pharmacy"
echo "  Address:   https://$shop"
echo "  Sign in:   $(sed -n 's/^PHARMACY_ADMIN_PHONE=//p' "$env_file")"
secret="$(journalctl -u pharmacy -o cat --no-pager 2> /dev/null |
  sed -nE 's/^ {4}([a-z0-9]{4}(-[a-z0-9]{4}){2})$/\1/p' | tail -n 1 || true)"
[ -z "$secret" ] || echo "  Password:  $secret, until you change it in the app"
echo "  Clock:     $(TZ="$timezone" date +%H:%M) in the shop. Wrong? Run this again with --timezone."
if [ -n "$review" ]; then
  echo
  echo "For the reviewers"
  echo "  Address:   https://$review"
  echo "  Sign in:   55500 00001 to 55500 00005"
  echo "  Password:  $(sed -n 's/^PHARMACY_DEMO_PASSWORD=//p' "$review_file")"
fi
echo "$line"
echo

# The DNS records that lead the names after it to this machine.
records() {
  echo
  printf "  Type: A    Name: %s    Value: $here\n" "$@"
  echo
}

if [ "${#elsewhere[@]}" -gt 0 ]; then
  echo "One thing is left. Where you bought the name, the DNS settings have to say this, and nothing else with"
  echo "the same name:"
  records "${elsewhere[@]}"
  echo "Some websites only want the part of the name in front of your own domain. Wait ten minutes, and run the"
  echo "same command once more."
  exit 1
elif [ "${#closed[@]}" -gt 0 ]; then
  echo "One thing is left: ${closed[*]} leads here, but nobody gets in from outside. Open the ports 80 and"
  echo "443 in the firewall of whoever rents out this machine. If they are open, delete any other DNS record"
  echo "with the same name. Then run the same command once more."
  said=''
  for address in "${closed[@]}"; do
    # Caddy writes down what it was told: {"msg":"will retry","error":"[name] … urn:… - the reason (order=…)"}
    why="$(journalctl -u caddy -o cat --since "@$asked" --no-pager 2> /dev/null | grep -F "[$address]" |
      sed -nE 's/.*"msg":"will retry","error":"(([^"\\]|\\.)*)".*/\1/p' | tail -n 1 |
      sed -E 's/.*urn:[^ ]* - //; s/ \((order|ca)=.*//; s/\\"/"/g' || true)"
    [ -z "$why" ] || said+=$'\n'"  $address: $why"
  done
  if [ -n "$said" ]; then
    printf '\n%s\n%s\n' "Let's Encrypt makes the certificate, and says this. If it speaks of too many tries, only wait \
until then:" "$said"
  else
    printf '\n%s\n\n' "Some machines only cannot see themselves from outside. If this opens on your phone, all is well:"
    printf '  https://%s/v1/hello\n' "${closed[@]}"
  fi
  exit 1
elif [ "${#late[@]}" -gt 0 ]; then
  # Right after a change this is normal. But there can also be two records, or only the one of an older machine.
  echo "This machine is ready, but ${late[*]} still leads to another one too. After a change of the DNS"
  echo "settings that can take some hours. They have to say this, and nothing else with the same name:"
  records "${late[@]}"
  exit
fi
echo "Everything works."
