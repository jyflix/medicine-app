import 'dart:async';
import 'dart:io';

import 'package:pharmacy_server/pharmacy_server.dart';

/// Runs the server until somebody stops it, or until the disk does not take a change. README.md
/// says how to set it up.
Future<void> main(List<String> arguments) => runZonedGuarded(
  () => _run(arguments),
  (error, stack) =>
      stderr.writeln('Something unexpected went wrong: ${error.runtimeType}.\n$stack'),
)!;

Future<void> _run(List<String> arguments) async {
  keepFilesPrivate();
  final PharmacyServer server;
  try {
    final config = Config.read(Platform.environment, arguments);
    if (config.isDemo) {
      stdout.writeln(
        config.demoPassword.isEmpty
            ? '\n'
                  '  THIS IS THE DEMO PHARMACY. EVERYBODY KNOWS ITS PASSWORDS.\n'
                  '  Do not put anything real into it, and do not let the internet reach it.\n'
            : '\n'
                  '  THIS IS THE DEMO PHARMACY. Do not put anything real into it.\n'
                  '  A folder "demo" from before it had a password of its own still has the one that\n'
                  '  everybody knows. Delete that folder, and the demo starts anew with yours.\n',
      );
    }
    server = await PharmacyServer.start(config, say: stdout.writeln);
    final now = DateTime.now();
    stdout.writeln(
      'The shop is open at http://${config.host}:${server.port}.\n'
      'It is ${'$now'.substring(11, 16)} here (${now.timeZoneName}). When the clock in the shop '
      'says something else, set the time zone.',
    );
  } on StartProblem catch (e) {
    return _leave(e.message);
  } on SocketException catch (e) {
    return _leave('Cannot listen for phones: ${e.osError?.message ?? e.message}.');
  } on FileSystemException catch (e) {
    return _leave('Cannot use ${e.path}: ${e.osError?.message ?? e.message}.');
  }

  var isStopping = false;
  Future<void> stop(ProcessSignal _) async {
    // Whoever asks twice does not want to wait.
    if (isStopping) exit(1);
    isStopping = true;
    await server.stop();
    stdout.writeln('The shop is closed.');
    await stdout.flush();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen(stop);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(stop);

  final reason = await server.broken;
  final why = reason is FileSystemException ? reason.osError?.message ?? reason.message : reason;
  await _leave('The server stopped, because the disk did not take a change: $why.');
}

/// Says why the server cannot go on, and ends it with an error, so that whatever looks after it
/// starts it again.
Future<void> _leave(String reason) async {
  stderr.writeln(reason);
  await stderr.flush();
  exit(1);
}
