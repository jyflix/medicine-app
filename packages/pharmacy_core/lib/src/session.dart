import 'enums.dart';
import 'json.dart';

/// Proof that someone signed in.
final class Session {
  const Session({required this.userId, required this.role, required this.token});

  factory Session.fromJson(Json j) => Session(
    userId: j.str('userId'),
    role: j.pick('role', Role.values),
    token: j.str('token', or: ''),
  );

  final String userId;
  final Role role;

  /// Sent with every request to a server. Empty in demo mode.
  final String token;

  Json toJson() => {'userId': userId, 'role': role.name, 'token': token};
}

/// What a new account is created from.
final class SignUp {
  const SignUp({
    required this.name,
    required this.phone,
    required this.password,
    this.email = '',
    this.role = Role.customer,
    this.vehicle = VehicleType.scooter,
    this.plate = '',
    this.licenceNo = '',
    this.referralCode = '',
    this.acceptsTerms = true,
  });

  factory SignUp.fromJson(Json j) => SignUp(
    name: j.str('name'),
    phone: j.str('phone'),
    password: j.str('password'),
    email: j.str('email', or: ''),
    role: j.pick('role', Role.values, or: Role.customer),
    vehicle: j.pick('vehicle', VehicleType.values, or: VehicleType.scooter),
    plate: j.str('plate', or: ''),
    licenceNo: j.str('licenceNo', or: ''),
    referralCode: j.str('referralCode', or: ''),
    acceptsTerms: j.flag('acceptsTerms', or: true),
  );

  final String name;
  final String phone;
  final String password;

  /// Empty when they gave none.
  final String email;

  /// Customer, shopkeeper or rider. Shopkeepers and riders wait for an admin's approval.
  final Role role;

  /// Only for riders, like [plate] and [licenceNo].
  final VehicleType vehicle;
  final String plate;
  final String licenceNo;

  /// The code of the customer who invited them. It only counts for customers.
  final String referralCode;

  /// Whether they accept the terms of use and the privacy policy. Without that there is no account.
  /// Apps from before this was asked say nothing about it, and people can still sign up with them.
  final bool acceptsTerms;

  Json toJson() => {
    'name': name,
    'phone': phone,
    'password': password,
    'email': email,
    'role': role.name,
    'vehicle': vehicle.name,
    'plate': plate,
    'licenceNo': licenceNo,
    'referralCode': referralCode,
    'acceptsTerms': acceptsTerms,
  };
}
