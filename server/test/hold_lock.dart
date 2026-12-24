import 'dart:io';

/// Locks the file it is given until it is killed, like another server would.
Future<void> main(List<String> arguments) async {
  final file = File(arguments.single).openSync(mode: FileMode.append)..lockSync();
  stdout.writeln('locked');
  await ProcessSignal.sigterm.watch().first;
  file.closeSync();
  exit(0);
}
