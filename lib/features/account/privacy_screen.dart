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
import 'widgets/folds.dart';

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
    // Nobody hears about the pharmacy before they have signed in there.
    final shop = isDemo ? null : ref.row(Col.settings, 'shop');
    final serverName = ref.watch(settingsProvider.select((s) => s.serverName));
    final name = shop?.name ?? serverName;
    const hasTiles = MapStyle.tiles != '';
    return AppPage(
      title: 'Privacy policy',
      children: [
        ReadFirst(
          icon: Icons.verified_user_rounded,
          isDemo
              ? 'This is a demo. What you type or photograph stays on this phone, even your mobile '
                    'number.${hasTiles ? ' Map pictures come from the internet.' : ''}'
                    '\n\nThe rest is for real pharmacies.'
              : '$name, the pharmacy you are connected to, keeps your data on its own server and '
                    'is responsible for it.',
        ),
        Folds([
          (icon: Icons.inventory_2_rounded, title: 'What we keep', child: const Points(_kept)),
          (icon: Icons.near_me_rounded, title: 'Your location', child: const Points(_location)),
          (icon: Icons.visibility_rounded, title: 'Who sees it', child: const Points(_seenBy)),
          (
            icon: Icons.map_rounded,
            title: hasTiles ? 'Map and apps' : 'Other apps',
            child: const Points([
              if (hasTiles)
                (
                  'Map',
                  'The pictures of the streets come from a map service on the internet '
                      '(${MapStyle.credit}). It learns the network address of your phone and which '
                      'part of town you look at, but not who you are or what you order.',
                ),
              (
                'Other apps on your phone',
                'They only get something when you tap for it: a number to call, an address for '
                    'directions, a web page, or a bill or medical card that you share.',
              ),
            ]),
          ),
          (icon: Icons.lock_rounded, title: 'Security', child: Points(_protection(forStore))),
          (icon: Icons.schedule_rounded, title: 'For how long', child: const Points(_time)),
          (icon: Icons.delete_rounded, title: 'Delete account', child: const Points(_deletion)),
          (icon: Icons.tune_rounded, title: 'Your choices', child: const Points(_choices)),
          if (shop == null)
            (
              icon: Icons.call_rounded,
              title: 'Contact',
              child: Points([
                (
                  isDemo ? 'Demo pharmacy' : name,
                  isDemo
                      ? 'It is made up, so there is nobody to ask. A real pharmacy shows its phone '
                            'number and email address here.'
                      : 'Its phone number and email address are here once you sign in.',
                ),
              ]),
            ),
        ]),
        if (shop != null) ShopContacts(shop),
        if (supportPage.isNotEmpty) PanelGroup(children: [SupportRow(supportPage)]),
        Text('Version $appVersion', textAlign: TextAlign.center, style: context.text.bodySmall),
      ],
    );
  }

  static const _kept = [
    (
      'Your account',
      'Name, mobile number and, if you add it, email address. For signing in, for calls about your '
          'orders, and for news and offers inside the app.',
    ),
    (
      'Addresses',
      'Up to 10, each with a name, a number and a pin on the map, so that the rider finds the '
          'door.',
    ),
    (
      'Orders',
      'What you ordered and for whom, prices, how you paid, notes, refunds, wallet and points. For '
          'your deliveries and the books of the pharmacy. The app takes no money itself, and it '
          'never asks for card or bank account numbers.',
    ),
    (
      'Health',
      'Prescriptions, with the names of the patient and the doctor and how to take each medicine. '
          'For you and your family, as far as you write it down: names, allergies, conditions, '
          'blood group, year of birth and language. Reminders, doses taken, refills and questions '
          'to the pharmacist. Used only for safe medicines, reminders and your medical card.',
    ),
    (
      'Messages and reviews',
      'Messages, photos, reviews, favourites and what you have read. Only the owner reads what you '
          'report. The app takes the place and the time out of a photo before it sends it.',
    ),
    (
      'Staff',
      'Also what they do in the app, and when. For riders also vehicle, number plate, licence '
          'number, trips, pay and cash.',
    ),
  ];

  static const _location = [
    (
      'When you set a pin',
      'The app asks your phone where you are only when you tap "Use my location", and uses that '
          'once.',
    ),
    (
      'When you deliver an order',
      'While a rider carries an order, $appName collects their location and sends it to the '
          'pharmacy, so that the customer can follow the delivery on the map, even when the app is '
          'closed or not in use. It stops when they arrive, and only the last place is kept. '
          'Riders can say no to this and deliver all the same.',
    ),
  ];

  static const _seenBy = [
    (
      'Pharmacists',
      'Name, number, address and orders. Also prescriptions, health details of your family, '
          'questions to the pharmacist and what you write about an order.',
    ),
    (
      'Owner',
      'The same without the prescriptions themselves, and also your other messages and your '
          'wallet.',
    ),
    (
      'Support',
      'Name, number, address, orders, wallet and messages, also those to the pharmacist. No '
          'prescriptions and no health details of your family.',
    ),
    (
      'Riders',
      'The one who brings your order sees your name, number and address, the items and what you '
          'write about the order, until the job is done. Before and after that, riders see your '
          'first name, roughly where it goes and what it costs, but not which medicines.',
    ),
    (
      'Other customers',
      'Your reviews, under a short name such as Asha R. Whoever invited you sees your first name.',
    ),
    (
      'Nobody else',
      'Nothing goes to advertisers or to companies that watch what people do. Only you see your '
          'reminders and doses. Whoever looks after the server could read what is on it, and by '
          'law the authorities can ask a pharmacy for its records.',
    ),
  ];

  static List<(String, String)> _protection(bool forStore) => [
    (
      'On the way',
      'Everything between your phone and the pharmacy is encrypted.'
          '${forStore ? '' : ' Only inside its own building a pharmacy may do without.'}',
    ),
    const (
      'Password',
      'Nobody can read it, not even the pharmacy. Against people who try out passwords the server '
          'looks at the network address of your phone, and soon forgets it again.',
    ),
    const (
      'On this phone',
      'A copy of what you can see, your basket, recent searches and what is not sent yet. All of '
          'it goes when you sign out, and none of it is part of the phone’s backups.',
    ),
  ];

  static const _time = [
    (
      'Until you delete it',
      'Addresses, family, reminders, refills and prescriptions. A prescription that an order was '
          'filled with stays with that order. An old name, number or email address is kept until '
          'you delete your account.',
    ),
    (
      'For a while',
      'The latest 300 messages of a chat and your latest 100 notifications. A phone that was not '
          'used for 60 days is signed out.',
    ),
    ('Orders and bills', 'They stay in the books of the pharmacy.'),
    (
      'Backups',
      'What was deleted is still in older backups of the pharmacy until newer ones take their '
          'place.',
    ),
  ];

  static const _deletion = [
    (
      'How to do it',
      '1. Open "Account", then "Settings". For staff "Settings" can also be under "More" or '
          '"Manage".\n'
          '2. Tap "Delete account".\n'
          '3. Enter your password and tap "Delete account" again.\n\n'
          'If you are blocked or not approved yet, "Delete account" is on the page that you see '
          'then. If you cannot sign in any more, ask the pharmacy. Removing the app does not '
          'delete your account.',
    ),
    (
      'What is deleted',
      'Name, number, email address, password, addresses, family, prescriptions, messages, photos, '
          'reviews, reminders, doses, refills, notifications and favourites. Your wallet balance '
          'and points are lost.',
    ),
    (
      'What is kept',
      'Past bills, without your name, number, address and notes. For prescription medicines the '
          'pharmacy has to show for years whom they were for, so the names of the patient and the '
          'doctor stay, and where the doctor works. A mark says whether your number has ordered '
          'before or was blocked, but nobody can read the number from it. If you worked there, '
          'your messages to customers stay without your name, and your name stays in the activity '
          'log.',
    ),
    (
      'Before you delete it',
      'Open orders have to be finished. Riders return the bag, deposit the cash and are paid. The '
          'last admin adds another one.',
    ),
  ];

  static const _choices = [
    (
      'Optional details',
      'Email address, family, allergies, reminders and reviews are up to you. The app works '
          'without them.',
    ),
    (
      'Permissions',
      'You can take back camera, photos, location and notifications at any time in the settings of '
          'your phone.',
    ),
    (
      'Your data',
      'You can read and change most of it in the app. Ask the pharmacy for the rest, or if '
          'something is wrong.',
    ),
    ('Children', 'An account is for adults. Parents can add their children to their own.'),
  ];
}
