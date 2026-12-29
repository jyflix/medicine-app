/// Why the server does not start, in words for whoever runs it.
final class StartProblem implements Exception {
  const StartProblem(this.message);

  /// Something is wrong with the saved data, and a person has to decide what to do about it.
  const StartProblem.damaged(String what)
    : message =
          '$what Nothing was changed. '
          'See "When the server refuses to start" in README.md for what to do.';

  final String message;

  @override
  String toString() => message;
}

/// What the server is told by its surroundings. README.md explains each setting.
final class Config {
  const Config({
    required this.data,
    this.host = '0.0.0.0',
    this.port = 8080,
    this.adminPhone = '',
    this.adminPassword = '',
    this.shopName = 'My pharmacy',
    this.webOrigin,
    this.isBehindProxy = false,
    this.isDemo = false,
    this.demoPassword = '',
  });

  factory Config.read(Map<String, String> environment, List<String> arguments) {
    for (final argument in arguments) {
      if (argument != '--demo') {
        throw StartProblem('Unknown option $argument. The only one there is is --demo.');
      }
    }
    String? read(String name) {
      final value = environment[name]?.trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final port = int.tryParse(read('PORT') ?? '8080') ?? -1;
    if (port < 0 || port > 65535) {
      throw const StartProblem('PORT must be a number up to 65535, such as 8080.');
    }
    final webOrigin = read('PHARMACY_WEB_ORIGIN');
    if (webOrigin != null && !RegExp(r'^https?://[^/*\s]+$').hasMatch(webOrigin)) {
      throw const StartProblem(
        'PHARMACY_WEB_ORIGIN must be the address of one website without a path, '
        'such as https://app.example.com.',
      );
    }
    final isBehindProxy = switch (read('PHARMACY_BEHIND_PROXY')?.toLowerCase()) {
      null || '0' || 'false' || 'no' || 'off' => false,
      '1' || 'true' || 'yes' || 'on' => true,
      // A typing mistake here must not open a door, see README.md.
      _ => throw const StartProblem('PHARMACY_BEHIND_PROXY must be 1 or 0.'),
    };
    return Config(
      data: read('DATA_DIR') ?? 'data',
      host: read('HOST') ?? '0.0.0.0',
      port: port,
      adminPhone: read('PHARMACY_ADMIN_PHONE') ?? '',
      // Spaces may be part of a password.
      adminPassword: environment['PHARMACY_ADMIN_PASSWORD'] ?? '',
      shopName: read('PHARMACY_SHOP_NAME') ?? 'My pharmacy',
      webOrigin: webOrigin,
      isBehindProxy: isBehindProxy,
      isDemo: arguments.contains('--demo'),
      demoPassword: environment['PHARMACY_DEMO_PASSWORD'] ?? '',
    );
  }

  /// The folder that holds everything the shop knows.
  final String data;

  /// The address to listen on. `0.0.0.0` stands for every network that the computer is in.
  final String host;

  /// 0 takes any port that is free.
  final int port;

  /// The phone number of the first admin, for a server that has no data yet.
  final String adminPhone;

  /// Their password. When it is empty, one is made up and shown once.
  final String adminPassword;

  /// What the shop is called at the first start. After that an admin can change it in the app.
  final String shopName;

  /// The one website that may call this server from a browser.
  final String? webOrigin;

  /// Whether a proxy in front tells who is calling.
  final bool isBehindProxy;

  /// Runs the demo pharmacy, apart from the real data.
  final bool isDemo;

  /// The password of everybody in the demo pharmacy, at its first start. When it is empty, it is
  /// the one that the app names. A demo that the internet can reach needs another.
  final String demoPassword;
}
