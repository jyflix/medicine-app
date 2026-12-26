import '../enums.dart';
import '../geo.dart';
import '../json.dart';

/// Someone the customer orders or sets reminders for.
final class Patient {
  const Patient({
    required this.id,
    required this.name,
    required this.relation,
    this.birthYear,
    this.bloodGroup,
    this.allergies = const [],
    this.conditions = const [],
    this.reads,
  });

  factory Patient.fromJson(Json j) => Patient(
    id: j.str('id'),
    name: j.str('name'),
    relation: j.str('relation'),
    birthYear: j.integerOrNull('birthYear'),
    bloodGroup: j.strOrNull('bloodGroup'),
    allergies: j.strings('allergies'),
    conditions: j.strings('conditions'),
    reads: j.pickOrNull('reads', DoseLanguage.values),
  );

  final String id;
  final String name;

  /// "Self", "Mother", "Son".
  final String relation;
  final int? birthYear;
  final String? bloodGroup;
  final List<String> allergies;
  final List<String> conditions;

  /// The language their doses are also written in, for somebody who is not sure in English.
  final DoseLanguage? reads;

  Json toJson() => {
    'id': id,
    'name': name,
    'relation': relation,
    if (birthYear != null) 'birthYear': birthYear,
    if (bloodGroup != null) 'bloodGroup': bloodGroup,
    'allergies': allergies,
    'conditions': conditions,
    if (reads != null) 'reads': reads!.name,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(birthYear: () => null)`.
  Patient copyWith({
    String? id,
    String? name,
    String? relation,
    int? Function()? birthYear,
    String? Function()? bloodGroup,
    List<String>? allergies,
    List<String>? conditions,
    DoseLanguage? Function()? reads,
  }) => Patient(
    id: id ?? this.id,
    name: name ?? this.name,
    relation: relation ?? this.relation,
    birthYear: birthYear == null ? this.birthYear : birthYear(),
    bloodGroup: bloodGroup == null ? this.bloodGroup : bloodGroup(),
    allergies: allergies ?? this.allergies,
    conditions: conditions ?? this.conditions,
    reads: reads == null ? this.reads : reads(),
  );
}

/// Extra details for riders.
final class RiderInfo {
  const RiderInfo({
    required this.vehicle,
    this.plate = '',
    this.licenceNo = '',
    this.online = false,
    this.at,
    this.heading = 0,
    this.rating = 0,
    this.ratingCount = 0,
  });

  factory RiderInfo.fromJson(Json j) => RiderInfo(
    vehicle: j.pick('vehicle', VehicleType.values),
    plate: j.str('plate', or: ''),
    licenceNo: j.str('licenceNo', or: ''),
    online: j.flag('online', or: false),
    at: j.objOrNull('at', GeoPoint.fromJson),
    heading: j.number('heading', or: 0),
    rating: j.number('rating', or: 0),
    ratingCount: j.integer('ratingCount', or: 0),
  );

  final VehicleType vehicle;
  final String plate;
  final String licenceNo;
  final bool online;
  final GeoPoint? at;
  final double heading;
  final double rating;
  final int ratingCount;

  Json toJson() => {
    'vehicle': vehicle.name,
    'plate': plate,
    'licenceNo': licenceNo,
    'online': online,
    if (at != null) 'at': at!.toJson(),
    'heading': heading,
    'rating': rating,
    'ratingCount': ratingCount,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(at: () => null)`.
  RiderInfo copyWith({
    VehicleType? vehicle,
    String? plate,
    String? licenceNo,
    bool? online,
    GeoPoint? Function()? at,
    double? heading,
    double? rating,
    int? ratingCount,
  }) => RiderInfo(
    vehicle: vehicle ?? this.vehicle,
    plate: plate ?? this.plate,
    licenceNo: licenceNo ?? this.licenceNo,
    online: online ?? this.online,
    at: at == null ? this.at : at(),
    heading: heading ?? this.heading,
    rating: rating ?? this.rating,
    ratingCount: ratingCount ?? this.ratingCount,
  );
}

/// Which of the eight avatar colours somebody has, 0 to 7. It comes from their id, so it is the
/// same on every phone and on every screen, also where the rest of their account is not known.
int tintOf(String id) =>
    // Not [String.hashCode], which can differ from one phone to the next.
    id.codeUnits.fold(0, (hash, unit) => (hash * 31 + unit) % 1000003) % 8;

/// What somebody's profile said until they changed it.
final class PastProfile {
  const PastProfile({required this.name, required this.phone, this.email, required this.until});

  factory PastProfile.fromJson(Json j) => PastProfile(
    name: j.str('name'),
    phone: j.str('phone'),
    email: j.strOrNull('email'),
    until: j.date('until'),
  );

  final String name;
  final String phone;
  final String? email;
  final DateTime until;

  Json toJson() => {
    'name': name,
    'phone': phone,
    if (email != null) 'email': email,
    'until': until.millisecondsSinceEpoch,
  };
}

final class AppUser implements Entity {
  const AppUser({
    required this.id,
    required this.role,
    required this.name,
    required this.phone,
    this.email,
    this.status = UserStatus.active,
    this.turnedDown = false,
    this.favourites = const [],
    this.patients = const [],
    this.rider,
    this.referralCode = '',
    this.referredBy,
    this.past = const [],
    this.confirmedAt,
    required this.createdAt,
  });

  factory AppUser.fromJson(Json j) => AppUser(
    id: j.str('id'),
    role: j.pick('role', Role.values),
    name: j.str('name'),
    phone: j.str('phone'),
    email: j.strOrNull('email'),
    status: j.pick('status', UserStatus.values, or: UserStatus.active),
    turnedDown: j.flag('turnedDown', or: false),
    favourites: j.strings('favourites'),
    patients: j.list('patients', Patient.fromJson),
    rider: j.objOrNull('rider', RiderInfo.fromJson),
    referralCode: j.str('referralCode', or: ''),
    referredBy: j.strOrNull('referredBy'),
    past: j.list('past', PastProfile.fromJson),
    confirmedAt: j.dateOrNull('confirmedAt'),
    createdAt: j.date('createdAt'),
  );

  @override
  final String id;
  final Role role;
  final String name;
  final String phone;
  final String? email;
  final UserStatus status;

  /// Blocked before anybody had approved them.
  final bool turnedDown;
  final List<String> favourites;
  final List<Patient> patients;
  final RiderInfo? rider;

  /// Code this customer shares to invite others.
  final String referralCode;
  final String? referredBy;

  /// Their earlier names, numbers and email addresses, oldest first. Without them, records that
  /// mention one would be missed when the account goes. No phone ever gets this.
  final List<PastProfile> past;

  /// When the shop made sure that this account and its [phone] are of the customer who comes to
  /// the counter or rings up. Null until then, and again once the number changes, because anybody
  /// can sign up with any number.
  final DateTime? confirmedAt;
  final DateTime createdAt;

  /// Whether the shop may file under it what it sells. See [confirmedAt].
  bool get isConfirmed => confirmedAt != null;

  /// Their avatar colour. See [tintOf].
  int get tint => tintOf(id);

  @override
  Json toJson() => {
    'id': id,
    'role': role.name,
    'name': name,
    'phone': phone,
    if (email != null) 'email': email,
    'status': status.name,
    if (turnedDown) 'turnedDown': true,
    'favourites': favourites,
    'patients': [for (final e in patients) e.toJson()],
    if (rider != null) 'rider': rider!.toJson(),
    'referralCode': referralCode,
    if (referredBy != null) 'referredBy': referredBy,
    if (past.isNotEmpty) 'past': [for (final e in past) e.toJson()],
    'confirmedAt': ?confirmedAt?.millisecondsSinceEpoch,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(email: () => null)`.
  AppUser copyWith({
    String? id,
    Role? role,
    String? name,
    String? phone,
    String? Function()? email,
    UserStatus? status,
    bool? turnedDown,
    List<String>? favourites,
    List<Patient>? patients,
    RiderInfo? Function()? rider,
    String? referralCode,
    String? Function()? referredBy,
    List<PastProfile>? past,
    DateTime? Function()? confirmedAt,
    DateTime? createdAt,
  }) => AppUser(
    id: id ?? this.id,
    role: role ?? this.role,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    email: email == null ? this.email : email(),
    status: status ?? this.status,
    turnedDown: turnedDown ?? this.turnedDown,
    favourites: favourites ?? this.favourites,
    patients: patients ?? this.patients,
    rider: rider == null ? this.rider : rider(),
    referralCode: referralCode ?? this.referralCode,
    referredBy: referredBy == null ? this.referredBy : referredBy(),
    past: past ?? this.past,
    confirmedAt: confirmedAt == null ? this.confirmedAt : confirmedAt(),
    createdAt: createdAt ?? this.createdAt,
  );
}

final class Address implements Entity {
  const Address({
    required this.id,
    required this.userId,
    required this.label,
    required this.recipient,
    required this.phone,
    required this.line1,
    this.line2 = '',
    this.landmark = '',
    required this.city,
    required this.pincode,
    required this.at,
    this.isDefault = false,
  });

  factory Address.fromJson(Json j) => Address(
    id: j.str('id'),
    userId: j.str('userId'),
    label: j.str('label'),
    recipient: j.str('recipient'),
    phone: j.str('phone'),
    line1: j.str('line1'),
    line2: j.str('line2', or: ''),
    landmark: j.str('landmark', or: ''),
    city: j.str('city'),
    pincode: j.str('pincode'),
    at: j.obj('at', GeoPoint.fromJson),
    isDefault: j.flag('isDefault', or: false),
  );

  @override
  final String id;
  final String userId;

  /// "Home", "Work" or anything the customer types.
  final String label;
  final String recipient;
  final String phone;
  final String line1;
  final String line2;
  final String landmark;
  final String city;
  final String pincode;
  final GeoPoint at;
  final bool isDefault;

  @override
  Json toJson() => {
    'id': id,
    'userId': userId,
    'label': label,
    'recipient': recipient,
    'phone': phone,
    'line1': line1,
    'line2': line2,
    'landmark': landmark,
    'city': city,
    'pincode': pincode,
    'at': at.toJson(),
    'isDefault': isDefault,
  };

  Address copyWith({
    String? id,
    String? userId,
    String? label,
    String? recipient,
    String? phone,
    String? line1,
    String? line2,
    String? landmark,
    String? city,
    String? pincode,
    GeoPoint? at,
    bool? isDefault,
  }) => Address(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    label: label ?? this.label,
    recipient: recipient ?? this.recipient,
    phone: phone ?? this.phone,
    line1: line1 ?? this.line1,
    line2: line2 ?? this.line2,
    landmark: landmark ?? this.landmark,
    city: city ?? this.city,
    pincode: pincode ?? this.pincode,
    at: at ?? this.at,
    isDefault: isDefault ?? this.isDefault,
  );
}
