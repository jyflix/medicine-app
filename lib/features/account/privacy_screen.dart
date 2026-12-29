import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/brand.dart';
import '../../core/edition.dart';
import '../../core/kit.dart';
import '../../core/state/reads.dart';
import '../../core/state/settings.dart';
import '../common/policies.dart';
import '../common/shop_contacts.dart';
import 'widgets/topic.dart';

/// The app's own privacy policy, for when neither the pharmacy nor whoever publishes the app has
/// one on the web.
///
/// People and both stores rely on every sentence of it. Whoever changes what the app or the server
/// keeps, who sees it or how long it stays, changes it here too.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDemo = ref.watch(backendProvider).isDemo;
    final Edition(:forStore, :supportPage) = ref.watch(editionProvider);
    final AppSettings(:streetMap, :serverName) = ref.watch(settingsProvider);
    // Nobody hears about the pharmacy before they have signed in there.
    final shop = isDemo ? null : ref.row(Col.settings, 'shop');
    final name = shop?.name ?? serverName;
    const hasTiles = MapStyle.tiles != '';
    return AppPage(
      title: 'Privacy policy',
      children: [
        TopicsStart(
          isDemo
              ? [
                  'You are in the demo. Its pharmacy is made up, and nothing that you type or '
                      'photograph leaves this phone.',
                  if (hasTiles && streetMap)
                    ' Only the pictures of the street map come from the internet.',
                  '\n\nBelow you can read what $appName does with your details once you use it with '
                      'a real pharmacy. That pharmacy keeps them on its own server and is '
                      'responsible for them.',
                ].join()
              : 'This is what $appName does with your details. $name, the pharmacy you are '
                    'connected to, keeps them on its own server and is responsible for them.',
        ),
        const Topic('What is kept, and what for', [
          (
            'Your account',
            'Your name and mobile number, and your email address if you give one. You sign in with '
                'your number or your email address, and the pharmacy can call you about an order. '
                'It can also send you news and offers inside the app.',
          ),
          (
            'Your addresses',
            'Up to 10, each with the name and number of whoever takes the order there, and with a '
                'pin on the map, so that the rider finds your door.',
          ),
          (
            'Your orders',
            'What you ordered and for whom, what it cost and how you paid, your notes, refunds, '
                'your wallet and your points. The pharmacy needs them to bring your order, to put '
                'things right and for its books. The app itself takes no money, and it never asks '
                'for the number of a card or a bank account.',
          ),
          (
            'Your health',
            'Photos of your prescriptions, with the names of the patient and the doctor and how to '
                'take each medicine. The names of the people you look after, and for you and them '
                'also allergies, conditions, blood group, year of birth and language, as far as '
                'you write them down. Your reminders, the doses you took, your refills and your '
                'questions to the pharmacist. The app uses all of this to hand out medicines '
                'safely, to remind you of them and to make a medical card that you can show to a '
                'doctor, and for nothing else.',
          ),
          (
            'What you write and send',
            'Messages and photos, so that the pharmacy can answer you. Reviews and stars, which '
                'help other customers. What you report about a review or a message, which only the '
                'owner reads. Also your hearts, and which messages and news you have read. The app '
                'takes the place and the time out of a photo before it sends it.',
          ),
          (
            'If you work for the pharmacy',
            'Also what you do in the app, and when. For riders also the vehicle, its number plate '
                'and the number of their licence, their trips, their pay and the cash they carry.',
          ),
        ]),
        const Topic('Where you are', [
          (
            'When you set a pin',
            'The app asks your phone where you are only when you tap "Use my location", and it '
                'uses that once.',
          ),
          (
            'When you deliver an order',
            'While a rider carries an order, $appName collects their location and sends it to the '
                'pharmacy, so that the customer can follow the delivery on the map, even when the '
                'app is closed or not in use. It stops when they arrive, and only the last place '
                'is kept. Riders can say no to this and deliver all the same.',
          ),
        ]),
        const Topic('Who sees it', [
          (
            'At the pharmacy',
            'Everybody there sees what their work needs, such as your name, your number, your '
                'address and your orders. Whoever checks and packs them also sees your '
                'prescriptions, the allergies, conditions and other health details in your '
                'family, your questions to the pharmacist and what you write about an order. The '
                'owner sees all of this apart from the prescriptions themselves, and also your '
                'other messages and your wallet. The help team sees your wallet and your '
                'messages, also those to the pharmacist, but neither your prescriptions nor the '
                'health details in your family.',
          ),
          (
            'Riders',
            'The one who brings your order sees your name, number and address, what is in the bag '
                'and what you write about the order, until the job is done. Before and after that, '
                'riders see your first name, roughly where it goes and what it costs, but not '
                'which medicines are in the bag.',
          ),
          (
            'Other customers',
            'Only a review that you write, under a short name such as Asha R. Whoever invited you '
                'also sees your first name.',
          ),
          (
            'Nobody else',
            'The app sends nothing to advertisers or to companies that watch what people do. Your '
                'reminders and the doses you took are shown to nobody but you. Whoever looks after '
                'the server could read what is on it, and the pharmacy can tell you who that is. '
                'By law the authorities can ask a pharmacy to show its records.',
          ),
        ]),
        const Topic(hasTiles ? 'The street map and other apps' : 'Other apps', [
          if (hasTiles)
            (
              'The street map',
              'The pictures of the streets come from a map service on the internet '
                  '(${MapStyle.credit}). It learns the network address of your phone and which '
                  'part of town you look at, but not who you are or what you order. You can switch '
                  'it off in "Settings". Then the app draws a map of its own.',
            ),
          (
            'Other apps on your phone',
            'They get something only when you tap for it, such as the number you call, the address '
                'you want to go to, the web page you open, and the bill or the medical card that '
                'you share.',
          ),
        ]),
        Topic('How it is protected', [
          (
            'On the way',
            'Everything between your phone and the pharmacy is encrypted.'
                '${forStore ? '' : ' Only inside its own building a pharmacy may do without.'}',
          ),
          const (
            'Your password',
            'It is kept in a form that nobody can read, not even the pharmacy. To stop people who '
                'try out passwords, the server looks at the network address of your phone, and '
                'soon forgets it again.',
          ),
          const (
            'On this phone',
            'There is a copy of what you can see, so that the app opens without a connection, and '
                'also your basket, your last searches and what you have not sent yet. All of it '
                'goes when you sign out, and none of it is part of the phone’s backups.',
          ),
        ]),
        const Topic('How long it stays', [
          (
            'Until you delete it',
            'Addresses, family members, reminders, refills and prescriptions go when you delete '
                'them. Only a prescription that an order was filled with stays with that order. If '
                'you change your name, number or email address, the pharmacy keeps the old one '
                'until you delete your account, so that it goes from everywhere then.',
          ),
          (
            'For a while',
            'A conversation keeps its latest 300 messages at most, and you keep your latest 100 '
                'notifications. A phone that was not used for 60 days is signed out.',
          ),
          (
            'Orders and bills',
            'They stay in the books of the pharmacy. The next part says what goes from them with '
                'your account.',
          ),
          (
            'Safety copies',
            'A pharmacy copies its records in case something breaks. What was deleted or replaced '
                'is still in the older copies until newer ones take their place.',
          ),
        ]),
        const Topic('Deleting your account', [
          (
            'How to do it',
            '1. Open "Account" and tap "Settings". At work, "Settings" can also be under "More" '
                'or "Manage".\n'
                '2. Tap "Delete account", near the end of the page.\n'
                '3. Type your password and tap "Delete account".\n\n'
                'If the pharmacy has blocked you, or has not approved you yet, "Delete account" is '
                'on the page that you see then. If you cannot sign in any more, ask the pharmacy. '
                'Your account is still there when you remove the app from your phone.',
          ),
          (
            'What goes',
            'Your name, number, email address and password, your addresses and family, '
                'prescriptions and messages with their photos, reviews and stars, reminders, '
                'doses, refills, notifications and hearts. What is left in your wallet and your '
                'points are lost too.',
          ),
          (
            'What stays',
            'Past bills, without your name, number, address and notes. For medicines on '
                'prescription the pharmacy has to be able to show for years whom they were for, so '
                'on those the names of the patient and the doctor stay, and where the doctor works. '
                'It also keeps a mark that says whether your number has ordered before or was '
                'blocked, but nobody can read the number from it. If you worked there, your '
                'messages to customers stay without your name, and your name stays in the list of '
                'who did what.',
          ),
          (
            'What has to be done first',
            'Open orders have to be finished. Riders bring back the bag, hand in the cash and '
                'are paid. The last admin adds another one.',
          ),
        ]),
        const Topic('What you decide', [
          (
            'What you write down',
            'Your email address, your family, allergies, reminders and reviews are up to you. The '
                'app works without them.',
          ),
          (
            'What your phone allows',
            'You can take back the camera, your photos, your location and notifications at any '
                'time in the settings of the phone.',
          ),
          (
            'What is known about you',
            'You can read most of it in the app and change it there. Ask the pharmacy if you want '
                'to know the rest, or if something is wrong.',
          ),
          (
            'Children',
            'An account is for adults. Parents can write down in their own what their children '
                'need.',
          ),
        ]),
        if (shop != null)
          ShopContacts(shop)
        else
          Topic(isDemo ? 'Whom to ask' : 'Ask $name', [
            (
              'About your details',
              isDemo
                  ? 'This pharmacy is made up, so there is nobody to ask. For a real one, its phone '
                        'number and email address are here.'
                  : 'Its phone number and email address are here as soon as you have signed in.',
            ),
          ]),
        if (supportPage.isNotEmpty) PanelGroup(children: [SupportRow(supportPage)]),
        Text(
          'This page belongs to version $appVersion of $appName.',
          textAlign: TextAlign.center,
          style: context.text.bodySmall,
        ),
      ],
    );
  }
}
