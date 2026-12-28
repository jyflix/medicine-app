# Helping out

Thank you for wanting to make this better. You do not have to write code for that: tell us what is
difficult in your pharmacy, read the medical sentences with the eyes of a pharmacist, check the doses
in a language that you grew up with, or say where these pages lost you.

- **Something does not work, or you have an idea:** open an
  [issue](https://github.com/jyflix/medicine-app/issues/new/choose).
- **Something is not safe:** please not in an issue, see [SECURITY.md](SECURITY.md).
- **A small repair:** just send a pull request.
- **Something bigger:** open an issue first, so that nobody works for nothing.

## Get started

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50. The checks use 3.50.4, and
another version may format a few lines differently.

```sh
git clone https://github.com/jyflix/medicine-app.git
cd medicine-app
flutter pub get
flutter run
```

[docs/development.md](docs/development.md) says what else your computer needs and how to run only some
of the tests. [docs/architecture.md](docs/architecture.md) shows how the app is built and where a
change belongs.

## Before you send it

GitHub checks every pull request the same way:

```sh
flutter pub get
(cd packages/pharmacy_core && dart pub get)
(cd server && dart pub get)

dart format .
dart analyze --fatal-infos lib test integration_test test_driver tool packages/pharmacy_core server
python3 tool/check_docs.py
(cd packages/pharmacy_core && dart test)
(cd server && dart test)
flutter test
```

The first three lines fetch the packages. You need them once, and again when the packages change.
Without them the analysis finds thousands of mistakes that are none.

`flutter test` runs everything, which takes 20 minutes on a usual computer. While you work, the tests
of the part you touched are enough, for example `flutter test test/features/shop_test.dart`.

## What we look at

- **The rules live in `packages/pharmacy_core`**, with a test for each. A screen may explain a rule,
  but it never decides anything.
- **Old data stays readable.** Phones and servers out there have records from the first version. A new
  field needs a sensible answer for records that do not have it.
- **Words are plain.** The app talks like a friendly person behind the counter: short sentences, no
  jargon, no blame, and a way out when something went wrong. Buttons say what happens.
- **Everybody can use it.** Large letters, a screen reader, dark colours and "less motion" work on
  every page. The tests in `test/shots` draw every screen to `build/shots`, so have a look at yours.
- **Motion means something.** Things move to show where they come from and what became of them, and
  every animation can be turned off.
- **Medical, legal and tax facts need a source.** Put it in the pull request, and in a comment if
  somebody could doubt it later.
- **Comments say why**, in whole sentences. What the code does, it can say itself.
- **One pull request, one topic.** The title says what changes for people: "Riders can see the floor",
  not "Refactor address widget".

Please never put real names, phone numbers or prescriptions into code, tests, issues or pictures.
How we treat each other stands in [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
