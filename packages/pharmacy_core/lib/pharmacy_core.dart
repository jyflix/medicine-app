/// Models, business rules and sample data shared by the app and the server.
///
/// `Db` holds the records, and what people do to them goes through an `Engine`. `viewOf` decides
/// who may see what, and `PharmacyApi` has the commands that an app can send. Smaller rules, such
/// as prices and opening hours, are functions that both sides can call.
library;

export 'src/access.dart';
export 'src/api.dart';
export 'src/db.dart';
export 'src/demo/autopilot.dart';
export 'src/drawer.dart';
export 'src/earnings.dart';
export 'src/engine/engine.dart'
    show Accounts, Engine, RoutePlanner, Touched, balanceOf, loginKey, phoneKey, streetPath;
export 'src/engine/passwords.dart';
export 'src/enums.dart';
export 'src/fault.dart';
export 'src/geo.dart';
export 'src/json.dart';
export 'src/models/care.dart';
export 'src/models/catalog.dart';
export 'src/models/drawer.dart';
export 'src/models/orders.dart';
export 'src/models/people.dart';
export 'src/models/shop.dart';
export 'src/models/supply.dart';
export 'src/models/talk.dart';
export 'src/money.dart';
export 'src/names.dart' show Help, helpFor;
export 'src/paths.dart';
export 'src/pricing.dart';
export 'src/register.dart';
export 'src/rules.dart';
export 'src/safety.dart' hide kindOf;
export 'src/search.dart';
export 'src/seed/demo_people.dart' show demoIds, demoLogins, demoPassword, demoPlanner, isDemoPhone;
export 'src/seed/demo_world.dart' show DemoWorld, buildDemoWorld, carryOnDemo;
export 'src/session.dart';
export 'src/supply.dart';
export 'src/text.dart' show webAddress;
