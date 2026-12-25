import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

// A few things that the system can do and dart:io cannot. They are part of every Unix, so no
// library has to be installed for them. Windows does without.

@Native<Uint32 Function(Uint32)>(symbol: 'umask')
external int _umask(int mask);

@Native<Int Function(Pointer<Uint8>, Int)>(symbol: 'open', isLeaf: true)
external int _open(Pointer<Uint8> path, int flags);

@Native<Int Function(Int)>(symbol: 'fsync', isLeaf: true)
external int _fsync(int file);

@Native<Int Function(Int)>(symbol: 'close', isLeaf: true)
external int _close(int file);

@Native<Int Function(Pointer<Uint8>, Pointer<Uint64>)>(symbol: 'statvfs', isLeaf: true)
external int _statvfs(Pointer<Uint8> path, Pointer<Uint64> answer);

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

/// How many bytes this program can still write to the disk that [folder] is on. Null when the
/// system does not say, or says it in another way than Linux with 64 bits does.
int? roomIn(Directory folder) {
  if (!Platform.isLinux || sizeOf<IntPtr>() != 8) return null;
  // Eleven numbers and a bit that is spare.
  final answer = Uint64List(32);
  if (_statvfs(utf8.encode('${folder.path}\x00').address, answer.address) != 0) return null;
  // How large a block is, times how many of them are free for programs like this one.
  return answer[1] * answer[4];
}
