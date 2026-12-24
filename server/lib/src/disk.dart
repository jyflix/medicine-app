import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

// Two things that the system can do and dart:io cannot. They are part of every Unix, so no
// library has to be installed for them. Windows does without.

@Native<Uint32 Function(Uint32)>(symbol: 'umask')
external int _umask(int mask);

@Native<Int Function(Pointer<Uint8>, Int)>(symbol: 'open', isLeaf: true)
external int _open(Pointer<Uint8> path, int flags);

@Native<Int Function(Int)>(symbol: 'fsync', isLeaf: true)
external int _fsync(int file);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int file);

/// Lets only the owner read what this program creates from now on.
///
/// Changing each file after it was made would leave a moment for others to open it.
void keepFilesPrivate() {
  if (!Platform.isWindows) _umask(0x3f); // 077: nothing for the group, nothing for others.
}

/// Makes the names of files that were just created or renamed in [folder] survive a power cut.
/// Flushing a file saves what is in it, but not that it is there.
void syncFolder(Directory folder) {
  if (Platform.isWindows) return;
  final file = _open(utf8.encode('${folder.path}\x00').address, 0);
  if (file < 0) return;
  // Some network drives refuse this, and there is nothing better to do for them.
  _fsync(file);
  _close(file);
}
