# Put it on phones

- [Android](#android): try it, sign it, Google Play
- [iPhone](#iphone): try it, sign it, the App Store
- [What the stores ask](#what-the-stores-ask)

To just look at the app on an Android phone, take the file from the
[latest release](https://github.com/jyflix/upchaar/releases/latest). It is the demo pharmacy. An app for a real
one has to be [built for it](make-it-yours.md#one-pharmacy-or-a-store).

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

For the releases that GitHub builds, the key has to be called `upchaar` and have the same password as its file. It also
has to be an RSA key with at least 2048 bits, because Google Play
[takes no other](https://support.google.com/googleplay/android-developer/answer/9842756).

### Google Play

```sh
flutter build appbundle --release --dart-define=STORE=true
```

This makes `build/app/outputs/bundle/release/app-release.aab`, which is what Google Play wants. Without a key of your
own the file has no signature at all, and Google Play does not take it. GitHub builds and signs the finished file for you:
[Into the stores](stores.md#google-play) says how, and where it goes.

## iPhone

This takes a Mac with Xcode, and Flutter [set up for iOS](https://docs.flutter.dev/platform-integration/ios/setup).

**On the simulator** nothing else is needed: open the Simulator app and call `flutter run`.

**On your own iPhone** a free Apple account is enough. The app then works for seven days, and has to be put on
the phone again after that:

1. Open `ios/Runner.xcworkspace` in Xcode.
2. Select Runner, then "Signing & Capabilities", and choose your team.
3. Change the bundle identifier from `com.jyflix.pharmacy` to one of your own. Only one team in the world can
   have each. Leave it as it is if this is the app that you send to the App Store, because both have to be the same.
4. Connect the phone and call `flutter run --release`.

**For other people** you need a paid Apple developer account. With it, take one more step in Xcode after the
first three above: select Runner, then "Signing & Capabilities", "+ Capability", "Time Sensitive Notifications".
Medicine reminders and the bell for new orders then get through while a Focus such as Sleep is on. It is not in
the project already because Apple does not sign it for a free account, and with that you could not try the app
on your own iPhone.

Then build the app, with the [ID of your team](stores.md#the-app-store):

```sh
bash tool/iphone.sh A1B2C3D4E5
```

This makes an `.ipa` file in `build/ios/ipa`. It cannot be sent to a phone like the file for Android. It goes to App
Store Connect, from there to testers with TestFlight, and to everybody through the App Store.
[Into the stores](stores.md#the-app-store) goes through all of it.

Every change to this project is built for a real iPhone and played through on a simulated one. If you put it on a
real one, [tell us how it went](https://github.com/jyflix/upchaar/issues/new/choose).

## What the stores ask

Both look closely at an app that sells medicines. They want an account in the name of the business, its papers, web
pages about privacy, a server for their testers, and answers about data and about the location of a rider.
[Into the stores](stores.md) has all of that, with the answers.
