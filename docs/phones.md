# Put it on phones

- [Android](#android): try it, sign it, Google Play
- [iPhone](#iphone): try it, sign it, the App Store
- [What the stores ask](#what-the-stores-ask)

To just look at the app on an Android phone, take the file from the
[latest release](https://github.com/jyflix/upchaar/releases/latest). It has the demo pharmacy in it and can
connect to any server.

Before you hand out an app of your own, give it your own name and identifier, see
[Make it yours](make-it-yours.md). Two apps with the same identifier cannot be on one phone, and no store takes
one that somebody else has already.

## Android

```sh
flutter build apk --release
```

This makes `build/app/outputs/flutter-apk/app-release.apk`, one file for all phones with Android 7 or later.
Without a key of your own it is signed with a test key, which every computer makes for itself. That is fine for
trying it. App stores refuse it, though, and a phone only takes a new version over an old one if both were signed
with the same key.

If you hand out the file yourself, without Google Play, register with Google and sign the app with your own key.
In 2027 Android phones everywhere begin to hold back apps whose maker is not registered, also outside Google
Play. See [Android developer verification](https://developer.android.com/developer-verification).

### Your own key

Make it once, before anybody gets the app:

```sh
bash tool/signing.sh
```

It puts the key and its password into the folder `upchaar-signing` in your home folder and tells Android's build
tool about it, in the file `android/key.properties`, which git ignores. **Keep a copy of that folder in a safe
place.** Without it nobody can ever update the app again. With it anybody can publish updates in your name.

If the [GitHub command line](https://cli.github.com) is installed and you are signed in, the script also gives a
copy to your repository as a secret, so that the releases that GitHub builds have the same signature.

To use a key that you have already, write `android/key.properties` yourself:

```properties
storeFile=/home/you/pharmacy.jks
storePassword=the password of the file
keyAlias=the name of the key in it
keyPassword=the password of the key
```

For the releases that GitHub builds, the key has to be called `upchaar` and have the same password as its file.

### Google Play

```sh
flutter build appbundle --release
```

This makes `build/app/outputs/bundle/release/app-release.aab`, which is what Google Play wants.

## iPhone

This takes a Mac with Xcode, and Flutter [set up for iOS](https://docs.flutter.dev/platform-integration/ios/setup).

**On the simulator** nothing else is needed: open the Simulator app and call `flutter run`.

**On your own iPhone** a free Apple account is enough. The app then works for seven days, and has to be put on
the phone again after that:

1. Open `ios/Runner.xcworkspace` in Xcode.
2. Select Runner, then "Signing & Capabilities", and choose your team.
3. Change the bundle identifier from `com.jyflix.pharmacy` to one of your own. Only one team in the world can
   have each.
4. Connect the phone and call `flutter run --release`.

**For other people** you need a paid Apple developer account. With it, take one more step in Xcode after the
first three above: select Runner, then "Signing & Capabilities", "+ Capability", "Time Sensitive Notifications".
Medicine reminders and the bell for new orders then get through while a Focus such as Sleep is on. It is not in
the project already because Apple does not sign it for a free account, and with that you could not try the app
on your own iPhone.

Then build the app:

```sh
flutter build ipa --release
```

This makes an `.ipa` file in `build/ios/ipa`. It cannot be sent to a phone like the file for Android. Make an entry
for the app in [App Store Connect](https://appstoreconnect.apple.com) and upload the file with Apple's app
Transporter. From there it goes to testers with TestFlight, and to everybody through the App Store.

Every change to this project is built for a real iPhone and played through on a simulated one. If you put it on a
real one, [tell us how it went](https://github.com/jyflix/upchaar/issues/new/choose).

## What the stores ask

- **An account in the name of the business.** Google asks for an
  [organization account](https://support.google.com/googleplay/android-developer/answer/13634885) for health apps,
  and that needs a D-U-N-S number. The number is free. Apple wants
  [apps for healthcare](https://developer.apple.com/app-store/review/guidelines/#legal) from the company itself and
  not from one person.
- **A privacy policy,** see [Papers and privacy](real-pharmacy.md#papers-and-privacy).
- **Why the app uses a rider's location in the background.** The customer follows the delivery on the map, and only
  while there is one. The app says so before the phone asks: on Android above "Continue" and "Not now", because
  Google wants a real choice, and on an iPhone above "Continue" alone, because Apple wants a single button. Riders
  who say no can deliver all the same. Google also wants a short film that shows it.
- **Which data the app collects.** The table in [Papers and privacy](real-pharmacy.md#papers-and-privacy) has the
  answer. For Apple, `ios/Runner/PrivacyInfo.xcprivacy` names every kind of data and what it is for. This file goes
  into the iPhone app, and what you tick under App Privacy in App Store Connect has to agree with it.
- **Whether the app encrypts anything.** It only uses HTTPS and what the phone itself offers, and that needs no
  papers. Apple finds this answer in `ios/Runner/Info.plist`, under `ITSAppUsesNonExemptEncryption`.
- **Whether you may sell medicines.** Both stores have rules of their own for pharmacies and ask for your licence.
  Read them before you start, because they differ from country to country and change often.
