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
- **A server that everybody can reach,** with HTTPS, see [The server](../server/README.md). The app from a store does
  not talk to any other.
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
[demos do not belong there](https://developer.apple.com/app-store/review/guidelines/#2.2). Six settings say which
one it is, where [the reviewers](#what-the-reviewers-need) sign in, and where your web pages are.
[Make it yours](make-it-yours.md#one-pharmacy-or-a-store) explains each of them. They are no secrets, and each may
stay empty.

GitHub builds the app for Google Play, so tell GitHub, with its [command line](https://cli.github.com):

```sh
gh variable set PHARMACY_SERVER --body "https://shop.example.com"
gh variable set PHARMACY_NAME --body "Asha Medicals"
gh variable set REVIEW_SERVER --body "https://try.example.com"
gh variable set PRIVACY_POLICY --body "https://example.com/privacy"
gh variable set TERMS_OF_USE --body "https://example.com/terms"
gh variable set SUPPORT_PAGE --body "https://example.com/help"
```

They count from the next release on, and `gh variable list` shows them. For the App Store you type the same six on
your Mac.

## Google Play

1. Make [your own key](phones.md#your-own-key), if you have none yet. Google refuses the test key, so without one of
   your own a release has no file for Google Play.
2. [Make a release](development.md#make-a-release).
3. [Create the app](https://support.google.com/googleplay/android-developer/answer/9859152) in
   [Play Console](https://play.google.com/console). Its package name is `com.jyflix.pharmacy`, or
   [what you made of it](make-it-yours.md#identifier).
4. [Create a release](https://support.google.com/googleplay/android-developer/answer/9859348) there under "Internal
   testing" and upload `Upchaar-google-play.aab`. Up to 100 people whom you choose can try it, while you fill in the
   forms. Look whether it opens at your pharmacy. When all is well, do the same under "Production". Google asks no
   organization for a [test with 12 people](https://support.google.com/googleplay/android-developer/answer/14151465).

Google signs what people get with
[a key that it keeps itself](https://support.google.com/googleplay/android-developer/answer/9842756). Yours only
proves that the file comes from you. So nobody can go from `Upchaar-android.apk` to the app from Google Play, or
back, without removing the old one first.

| File | Where it goes |
| --- | --- |
| `Upchaar-google-play.aab` | into Play Console |
| `Upchaar-android.apk` | straight onto a phone, without a store. It opens as the demo |
| The `.ipa` file from your Mac | into App Store Connect, see below |
| `upchaar-server-linux-….tar.gz` | onto the [machine of the server](../server/README.md) |

## The App Store

This takes a Mac, and no knowledge of Xcode. One command looks whether everything is there, says what is missing and
how to get it, and builds the app.

1. In Xcode, open Settings, "Apple Accounts", and sign in with the account that belongs to your business.
2. Find the [ID of your team](https://developer.apple.com/help/glossary/team-id/). It stands at
   [developer.apple.com/account](https://developer.apple.com/account) under "Membership details".
3. Build the app, with your own settings and your own ID:

   ```sh
   git clone https://github.com/jyflix/upchaar.git
   cd upchaar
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
   your own iPhone with TestFlight, and then add it to the version that you send to the review.

Medicine reminders get through a Focus such as Sleep only after [one more step in Xcode](phones.md#iphone), which
comes before the build.

When the build stops, the reason stands near the end. These are the usual ones:

| It says | What to do |
| --- | --- |
| No Accounts, or No signing certificate | Sign in as in step 1. |
| Your team has no devices | Apple wants to know one iPhone. Put the app [on yours](phones.md#iphone) once, with the team of your business. |
| Failed Registering Bundle Identifier | The identifier belongs to somebody else. Choose [your own](make-it-yours.md#identifier). |
| iOS … is not installed | In Xcode, open Settings, "Components", and get iOS. |
| PLA Update available | Apple has a new agreement. Whoever made the account has to accept it at [developer.apple.com/account](https://developer.apple.com/account). |

Before you send either store another file, raise the number behind the `+` in `pubspec.yaml`. Both compare it.

Apple finds in the app that it needs no papers about encryption, because it only uses HTTPS and what the phone itself
offers.

## What the reviewers need

Those who check the app at [Google](https://support.google.com/googleplay/android-developer/answer/15748846) and
[Apple](https://developer.apple.com/app-store/review/guidelines/#2.1) want to see everything, from any country and at
any hour. In your real shop they would see real prescriptions, so send them to the demo that is built into the app. It
has every role, needs no server, and lets everybody in. Two things are left for you:

1. Sign up as a customer at your own pharmacy, for them, with a password that you use nowhere else. Order nothing with
   it that somebody would miss.
2. [Ask Apple](https://developer.apple.com/contact/) before you send the app in whether the demo may stand in for
   accounts of your team. Their [rule 2.1](https://developer.apple.com/app-store/review/guidelines/#2.1) wants that.

This is the text for them. Change what is written in capital letters. Apple has one field for the text and one for a
sign-in, which is that of the customer. At Google it goes under "App content",
"[Sign-in details](https://support.google.com/googleplay/android-developer/answer/9859455)". If a field there is too
short, put the text on a web page and give its address.

```text
The app of YOUR PHARMACY, a licensed pharmacy in India. Customers order medicines, the shop packs
them and its own riders bring them. The app takes no payments: people pay at the door in cash, by
UPI or by card. It talks to the server of the pharmacy, and its map pictures come from
OpenStreetMap.
Tried on: YOUR PHONES

HOW TO SEE EVERYTHING
The app opens at our real pharmacy. A demo pharmacy is built in, with every role and every page of
the app. It needs no account, and everything in it is made up:
1. Tap "Skip", and on the sign-in page "Try the demo".
2. Choose one of the five roles, type any 10-digit number and tap "Continue". There is no password.
3. For another role, sign out or tap "Switch role". Both are in the tab at the far right.

ONE ORDER, WITH ONE PHONE
The demo plays everybody else.
1. Customer: tap "Add" next to Paracetamol 650, "View basket" and "Checkout", and swipe to order.
   Tap "Track order". The shop packs the bag, and a rider brings it, in a few minutes.
2. Shopkeeper: open a new order, accept it, check off the medicines and hand over the bag.
3. Rider: accept an order, pick up the bag and bring it to the door. The app shows every step.
4. Admin: see the sales, and change the shop, the medicines and the people.
5. Support: answer a customer who has a question about an order.

OUR REAL PHARMACY
Mobile number YOUR NUMBER, password YOUR PASSWORD. Please order nothing there, because our
pharmacist would pack it.
Location: a customer can use it to put the pin at the door. A rider shares it with the pharmacy and
the customer while a bag is on its way, also when the rider uses another app. The app says so before
the phone asks, and a rider who does not allow it can deliver all the same. The demo does not use
the location of a rider, so here is a film of it: YOUR FILM

MORE
Delete an account: at the real pharmacy, make a new one with "Create account" and any number,
because no code is sent. Then open "Account", "Settings", "Delete account".
Report a review: as the customer of the demo, tap Paracetamol 650, and "Report" under one of its
reviews. The admin finds it under "Manage", "Tickets", and can hide it and block whoever wrote it.
Prescription medicines: they only leave after a pharmacist has checked the prescription. The most
strictly controlled ones (Schedule H1 and X) are never delivered.
```

For the film, let a rider of yours bring an order out on the street, once with an Android phone and once with an iPhone:
what the app says about the location, the question of the phone, the rider moving on the customer's map, and what stays
on the screen while the rider uses another app. Google wants it
[at most 30 seconds long](https://support.google.com/googleplay/android-developer/answer/9799150), and Apple may ask for
[a film](https://developer.apple.com/distribute/app-review/) of what is hard to try.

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
- **Precise location,** which Google asks everybody about
  [from 27 January 2027 on](https://support.google.com/googleplay/android-developer/answer/17033915): "Live tracking"
  for the rider, and "One time location sharing" for the pin at the door.
- **The description of the app** has to say that it
  [is not a medical device and does not diagnose, treat, cure, or prevent any medical condition](https://support.google.com/googleplay/android-developer/answer/16679511).
