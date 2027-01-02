# Into the stores

How the app gets into Google Play and the App Store. Both look closely at an app that sells medicines, and at both
of them people try it by hand. The rules here are those of December 2026. They change often, so follow the link
behind a rule before you rely on it.

1. [What has to be ready first](#what-has-to-be-ready-first)
2. [Six settings](#six-settings)
3. [Google Play](#google-play)
4. [The App Store](#the-app-store)
5. [What the reviewers need](#what-the-reviewers-need)
6. [The questions about data](#the-questions-about-data)

## What has to be ready first

The first two take the longest, so begin with them.

- **A registered business.** Google takes apps about health only from an
  [organization account](https://support.google.com/googleplay/android-developer/answer/13634885), and Apple wants
  them from [the company itself](https://developer.apple.com/app-store/review/guidelines/#5.1.1) and not from one
  person. A shop that belongs to one person without a company only gets a
  [personal account](https://developer.apple.com/help/account/membership/program-enrollment/) from Apple. Then
  [ask Apple](https://developer.apple.com/contact/) before you pay for anything.
- **A D-U-N-S number.** Every business can get one, it is free, and
  [Google](https://support.google.com/googleplay/android-developer/answer/13628312) and
  [Apple](https://developer.apple.com/help/account/membership/D-U-N-S/) both ask for it. It can take a month. Write
  the name and the address the same way everywhere, letter for letter as on your papers.
- **Both accounts.** The one at Google costs
  [25 dollars once](https://support.google.com/googleplay/android-developer/answer/6112435). Have
  [a paper about the business](https://support.google.com/googleplay/android-developer/answer/15633622) ready, and
  the passport or ID card of whoever acts for it. The one at Apple costs
  [99 dollars a year](https://developer.apple.com/programs/enroll/) and needs a website and an email address with a
  name of your own. In India you join
  [in the Apple Developer app](https://developer.apple.com/help/account/membership/program-enrollment/) on an iPhone,
  an iPad or a Mac.
- **Your drug licence.** Apple
  [asks for papers](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review) with an
  app like this, so put the licence and the registration of the business into one PDF. Google wants you to
  [keep the law](https://support.google.com/googleplay/android-developer/answer/16679511) and takes such papers
  [before the first review](https://support.google.com/googleplay/android-developer/answer/6320428). Offer the app only
  in the country of your licence, because any other can ask for papers of its own.
- **A server that everybody can reach,** with HTTPS. The app from a store does not talk to any other. And a second one
  for [the reviewers](#what-the-reviewers-need). [One command](../server/README.md#set-it-up) sets up both.
- **Web pages** that open for everybody, without a password and not as a PDF:

| Page | What it says |
| --- | --- |
| Privacy policy | What the app takes and why, who gets it, how long it stays, how people have it erased, and how they reach you ([Google](https://support.google.com/googleplay/android-developer/answer/10144311), [Apple](https://developer.apple.com/app-store/review/guidelines/#5.1.1)). [Papers and privacy](real-pharmacy.md#papers-and-privacy) says where everything goes |
| Deleting an account | The name of the app, the way to do it in there, an address to write to, and what you have to keep ([Google](https://support.google.com/googleplay/android-developer/answer/13327111)). A part of the privacy policy with a heading of its own is enough |
| Terms of use | What nobody may write in a review or a message ([Google](https://support.google.com/googleplay/android-developer/answer/9876937), [Apple](https://developer.apple.com/app-store/review/guidelines/#1.2)) |
| Help | How to reach you about the app ([Apple](https://developer.apple.com/app-store/review/guidelines/#1.5)) |

When somebody asks you by email to delete their account, call their number first, to be sure that it is them. Then
open them under People, tap "Reset password", sign in as them and delete it. Nobody can sign in to an account
that you have blocked, so unblock it first, on the same page.

## Six settings

The app from a store opens at your pharmacy, because
[demos do not belong there](https://developer.apple.com/app-store/review/guidelines/#2.2). It also leaves out the page
in front of the demo that says who made it. Six settings say which pharmacy it is, where
[the reviewers](#what-the-reviewers-need) sign in, and where your web pages are.
[Make it yours](make-it-yours.md#one-pharmacy-or-a-store) explains each of them. They are no secrets. The first one
is needed, and without the others the stores have questions.

Everything from here on is typed on your computer, in the folder of the project. Get it once, with GitHub's
[command line](https://cli.github.com), and go into it again in each new window:

```sh
gh auth login
git clone https://github.com/jyflix/upchaar.git
cd upchaar
```

GitHub builds the app for Google Play, so tell GitHub:

```sh
gh variable set PHARMACY_SERVER --body "https://shop.example.com"
gh variable set PHARMACY_NAME --body "Asha Medicals"
gh variable set REVIEW_SERVER --body "https://try.example.com"
gh variable set PRIVACY_POLICY --body "https://example.com/privacy"
gh variable set TERMS_OF_USE --body "https://example.com/terms"
gh variable set SUPPORT_PAGE --body "https://example.com/help"
```

`gh variable list` shows them. For the App Store you type the same six on your Mac.

## Google Play

1. Make [your own key](phones.md#your-own-key), if you have none yet, and fill in the [six settings](#six-settings).
   Google refuses the test key as well as the demo.
2. Let GitHub build the file. In less than ten minutes it is here, and called `Upchaar-google-play.aab`:

   ```sh
   rm -f Upchaar-google-play.aab
   gh workflow run google-play.yml
   sleep 10
   run=$(gh run list --workflow google-play.yml --limit 1 --json databaseId --jq '.[0].databaseId')
   gh run watch "$run" --exit-status && gh run download "$run" --name google-play
   ```

3. [Create the app](https://support.google.com/googleplay/android-developer/answer/9859152) in
   [Play Console](https://play.google.com/console). Its package name is `com.jyflix.pharmacy`, or
   [what you made of it](make-it-yours.md#identifier). Google may know this name from a release, and then wants
   [a proof](#when-google-wants-a-proof) that its key is yours.
4. [Create a release](https://support.google.com/googleplay/android-developer/answer/9859348) there under "Internal
   testing" and upload `Upchaar-google-play.aab`. Up to 100 people whom you choose can try it, while you fill in the
   forms. Sign in there with your own number, because the first page has the right name even when the address is wrong.
   When all is well, create a release under "Production" too, and take the same file there with "Add from library",
   because Google does not take it twice. Google asks no organization for a
   [test with 12 people](https://support.google.com/googleplay/android-developer/answer/14151465).
5. Open "Publishing overview" and press
   "[Send for review](https://support.google.com/googleplay/android-developer/answer/9859654)". Nothing goes to Google
   before that. As soon as Google says yes, a first version is in the store by itself. So let your shop be ready by then.

Google signs what people get with
[a key that it keeps itself](https://support.google.com/googleplay/android-developer/answer/9842756). Yours only
proves that the file comes from you. So nobody can go from `Upchaar-android.apk` to the app from Google Play, or
back, without removing the old one first.

### When Google wants a proof

Play Console shows the page "Android developer verification". There, under "Package names", it
[asks for a key and shows a short text](https://support.google.com/googleplay/android-developer/answer/16761053). The
key is the one that `Upchaar-android.apk` is signed with. Copy the text, and let GitHub put it into the app:

```sh
rm -f Upchaar-proof-for-google.apk
gh workflow run google-proof.yml -f text="the text that Google shows"
sleep 10
run=$(gh run list --workflow google-proof.yml --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$run" --exit-status && gh run download "$run" --name proof-for-google
```

Upload `Upchaar-proof-for-google.apk` there. Nobody ever installs that file.

### Which file goes where

| File | Where it goes |
| --- | --- |
| `Upchaar-google-play.aab` | into Play Console |
| `Upchaar-android.apk` | straight onto a phone, without a store. It opens as the demo |
| The `.ipa` file from your Mac | into App Store Connect, see below |
| `upchaar-server-linux-….tar.gz` | onto the [machine of the server](../server/README.md) |

## The App Store

This takes a Mac, and no knowledge of Xcode. One command looks whether everything is there, says what is missing and
how to get it, and builds the app.

1. Get [Xcode](https://apps.apple.com/app/xcode/id497799835). It needs a Mac with an Apple chip, and
   [macOS 26.6](https://developer.apple.com/xcode/system-requirements/) or newer. For a Mac with an Intel chip there
   is [Xcode 26.6](https://developer.apple.com/download/all/), or 26.3 if it has to stay on macOS 15. Apple takes apps
   from both [until April 2027](https://developer.apple.com/app-store/submitting/). In Xcode, open Settings,
   "Apple Accounts", and sign in with the account that belongs to your business.
2. Find the [ID of your team](https://developer.apple.com/help/glossary/team-id/). It stands at
   [developer.apple.com/account](https://developer.apple.com/account) under "Membership details". If the account is
   new, also [register one iPhone or iPad](https://developer.apple.com/help/account/devices/register-a-single-device/)
   there. Any will do, and Xcode needs one before it signs anything.
3. Build the app in [the folder of the project](#six-settings), with your own settings and your own ID. A new window
   has forgotten the settings, so type them again there:

   ```sh
   export PHARMACY_SERVER="https://shop.example.com"
   export PHARMACY_NAME="Asha Medicals"
   export REVIEW_SERVER="https://try.example.com"
   export PRIVACY_POLICY="https://example.com/privacy"
   export TERMS_OF_USE="https://example.com/terms"
   export SUPPORT_PAGE="https://example.com/help"
   bash tool/iphone.sh A1B2C3D4E5
   ```

4. [Add the app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) in
   [App Store Connect](https://appstoreconnect.apple.com). Its bundle ID is `com.jyflix.pharmacy`, or
   [what you made of it](make-it-yours.md#identifier). If the list does not have it yet,
   [register it](https://developer.apple.com/help/account/identifiers/register-an-app-id/) first.
5. Drag the `.ipa` file into [Transporter](https://apps.apple.com/app/transporter/id1450874784), a free app from
   Apple, and [send it off](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/). Try it on
   your own iPhone with
   [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/), and then
   add it to the version that you send to the review.

Medicine reminders get through a Focus such as Sleep only after [one more step in Xcode](phones.md#iphone), which
comes before the build.

When the build stops, the reason stands near the end. These are the usual ones:

| It says | What to do |
| --- | --- |
| No Accounts, or No signing certificate | Sign in as in step 1. |
| Your team has no devices | [Read the UDID](https://developer.apple.com/documentation/xcode/locating-device-identifiers) of an iPhone or iPad, and [register it](https://developer.apple.com/help/account/devices/register-a-single-device/). |
| Failed Registering Bundle Identifier | The identifier belongs to somebody else. Choose [your own](make-it-yours.md#identifier). |
| iOS … is not installed | Get it with `xcodebuild -downloadPlatform iOS`, or in Xcode under Settings, "Components". |
| PLA Update available | Apple has a new agreement. Whoever made the account has to accept it at [developer.apple.com/account](https://developer.apple.com/account). |

Both stores take each build number only once. So every file for them gets one of its own, the minutes since 1970, and
you can send as many as you like. Only when a version is out in the App Store, the next file needs a
[higher version](https://developer.apple.com/library/archive/technotes/tn2420/_index.html) too. Raise it as for
[a release](development.md#make-a-release).

Apple finds in the app that it needs no papers about encryption, because it only uses HTTPS and what the phone itself
offers.

## What the reviewers need

Those who check the app at [Google](https://support.google.com/googleplay/android-developer/answer/15748846) and
[Apple](https://developer.apple.com/app-store/review/guidelines/#2.1) want to see everything, from any country and at
any hour. In your real shop they would see real prescriptions, so give them the demo pharmacy, with an address of its
own:

1. Let a second name such as `try.example.com` lead to the machine of your server, and run this there. At the end it
   shows the password for the reviewers, which nobody else knows:

   ```sh
   curl -fsSLO https://raw.githubusercontent.com/jyflix/upchaar/main/server/install.sh
   sudo bash install.sh shop.example.com try.example.com
   ```

   It begins anew every day, at 06:25 by the clock of the machine, which mostly is UTC. So everybody finds the same
   pharmacy, whatever others did there. Nobody can delete, block or take over the five accounts below.
2. Set `REVIEW_SERVER` to its address, see [Six settings](#six-settings). In the app you then build, mobile numbers that
   begin with 55500 sign in there, and all others at your pharmacy.
3. Leave it running as long as the app is in a store, because every new version is looked at again.

This is the text for them. Change what is written in capital letters. Apple has one field for the text and one for a
sign-in, which is best the customer's. At Google it goes under "App content",
"[Sign-in details](https://support.google.com/googleplay/android-developer/answer/9859455)", where you can add all five
people. If a field there is too short, put the text on a web page and give its address.

```text
The app of YOUR PHARMACY, a licensed pharmacy in India. Customers order medicines, the shop packs
them and its own riders bring them. The app takes no payments: people pay at the door in cash, by
UPI or by card. It talks to the server of the pharmacy, and its map pictures come from
OpenStreetMap.
Tried on: YOUR PHONES

HOW TO GET IN
Tap "Skip" and sign in with one of these numbers. They open a test pharmacy, where everything is
made up. It starts afresh every day, then sign in again. The password is always YOUR PASSWORD
Customer    55500 00001
Shopkeeper  55500 00002
Rider       55500 00003
Owner       55500 00004
Support     55500 00005

WHY AN ACCOUNT
An order of medicines needs an adult with a name, a number and an address, and often a prescription.
Anybody in our area can sign up in the app, without an invitation. To look around first, tap "Try
the demo" on the sign-in page. It has all five roles too, and there the app plays everybody else.

ONE ORDER, WITH ONE PHONE
1. Customer: tap the plus next to Paracetamol 650, "View basket" and "Checkout", and swipe "Swipe
   to order". Sign out at the end of the tab "Account".
2. Shopkeeper: tap "New orders", the order of Ananya Rao and "Accept order". Tap the medicine, then
   "Mark as packed". Write down the four digits of the pickup code. Sign out at the end of the tab
   "More".
3. Rider: scroll to the order for Jeevan Bima Nagar with 1 item and swipe "Swipe to accept". Gone
   after a minute? Tap "Show" beside the missed orders. Tap "Reached pharmacy" and type the four
   digits. The app says what it does with the location. Tap "Continue" and allow it. Sign out under
   "Account", "Settings".
4. Customer: tap "Orders", "Track order" at the order with Paracetamol 650, and "Show" next to the
   code. Write down the four digits. Sign out.
5. Rider: tap "Deliver to Ananya", and "Continue" if the app asks again. Swipe "Swipe on arrival".
   The app stops using the location. Tap "Cash collected", type the four digits and tap "Done".

LOCATION
It is for the waiting customer, not to check on staff. While a rider carries an order, the customer
sees them come on the map, also while the rider uses another app. A rider who does not allow it can
deliver all the same. The test pharmacy in Bengaluru ignores positions more than 200 km away, so
with you the rider stays at the shop. Film of a ride: YOUR FILM

MORE
Delete an account: make a new one with "Create account" and any number that begins with 55500,
because no code is sent. Then tap "Account", "Settings", "Delete account".
Report a review: as the customer, tap Paracetamol 650, and the flag beside one of its reviews. The
owner finds it under "Manage", "Tickets", and can hide it and block whoever wrote it.
Prescription medicines: they only leave after a pharmacist has checked the prescription. The most
strictly controlled ones (Schedule H1 and X) are never delivered.
```

For the location, Google asks for a film of
[at most 30 seconds](https://support.google.com/googleplay/android-developer/answer/9799150), and Apple may ask for
[one](https://developer.apple.com/distribute/app-review/) of what is hard to try. Film steps 3 and 5 of a ride at your
own pharmacy: what the app says about the location, the question of the phone, the rider moving on the customer's map,
and what stays on the screen while the rider uses another app. Do it once with an Android phone and once with an iPhone,
because Apple wants to see its own. Until you have that one, leave out the sentence with YOUR FILM.

## The questions about data

Both stores show people what the app does with their data, and ask you for it. These answers are about the app as it
is, published by the pharmacy that also runs the server. Whoever changes what the app collects has to change them too,
and `PrivacyInfo.xcprivacy`, which says the same inside the iPhone app.

### Google: data safety

[This form](https://support.google.com/googleplay/android-developer/answer/10787469) is under "App content". The app
collects data: **yes**. All of it is encrypted on its way: **yes**, because the app from a store only uses HTTPS. People
can ask you to delete it: **yes**. Somebody independent has checked the security: **no**.

Then tick the types below and no others. All are collected and none only for a moment ("ephemeral"). Only the
approximate location is shared as well, with the map service. Every type is for "App functionality", and some for more:

| Type of data | What it is here | Required | Also for |
| --- | --- | --- | --- |
| Name, Phone number | the account | yes | Account management, Fraud prevention |
| Email address | the account | no | Account management |
| User IDs | the account | yes | Account management, Developer communications, Advertising or marketing |
| Address | where an order goes | yes | Fraud prevention |
| Other info | year of birth, a rider's licence and number plate | yes | Fraud prevention |
| Precise location | the pin at the door, a rider on the way | yes | |
| Approximate location | the part of the map that somebody looks at | no | |
| Health info | prescriptions, allergies, reminders | no | Fraud prevention |
| Purchase history | orders | yes | Personalization, Fraud prevention |
| Other financial info | the wallet, what a rider earns | yes | |
| App interactions | which messages somebody has read | yes | |
| Other in-app messages, Photos, Other user-generated content, Other actions | chats, photos, reviews, hearts on products | no | |

### Apple: privacy labels

[These questions](https://developer.apple.com/app-store/app-privacy-details/) are in App Store Connect under "App
Privacy". Tick the types below and no others. All of them are for "App Functionality" and linked to the person, and none
is used for tracking. Press "Publish" at the end.

| Type of data | What it is here | Also for |
| --- | --- | --- |
| Name, Email Address, Phone Number, Physical Address | the account, and where an order goes | |
| User ID | the account | Developer's Advertising or Marketing |
| Precise Location | the pin at the door, a rider on the way | |
| Health | prescriptions, allergies, reminders | |
| Sensitive Info | "Pregnant" can be chosen for somebody in the family | |
| Purchase History | orders | Product Personalization, Analytics |
| Payment Info, Other Financial Info | cash, UPI or card, the wallet, what a rider earns | |
| Emails or Text Messages, Photos or Videos, Customer Support, Other User Content | chats, photos, reviews | |
| Product Interaction | which messages somebody has read, hearts on products | |
| Other Data Types | year of birth, a rider's licence and number plate | |

### Both: the age

The terms of use say that an account is for people of 18 or older, and both stores have to say the same. At Google,
choose nothing but "18 and over" under
["Target audience and content"](https://support.google.com/googleplay/android-developer/answer/9867159). Apple works
out 16+ from your answers. Then choose
["Override to Higher Age Rating"](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/)
and 18+.

### Google: the other forms

- **Health apps:** tick
  ["Medication and Treatment Management" and "Healthcare Services and Management"](https://support.google.com/googleplay/android-developer/answer/14738291).
- **Foreground services:** choose
  ["User-initiated location sharing"](https://support.google.com/googleplay/android-developer/answer/13392821), and add
  the link to the film with the Android phone, see [What the reviewers need](#what-the-reviewers-need).
- **Precise location,** which Google wants from every such app
  [by 27 January 2027](https://support.google.com/googleplay/android-developer/answer/17033915): "Live tracking"
  for the rider, and "One time location sharing" for the pin at the door.
- **The description of the app** has to say that it
  [is not a medical device and does not diagnose, treat, cure, or prevent any medical condition](https://support.google.com/googleplay/android-developer/answer/16679511).
