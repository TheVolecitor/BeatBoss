import 'dart:ffi' as ffi;
import 'dart:io';

typedef _MalloptNative = ffi.Int32 Function(ffi.Int32 param, ffi.Int32 value);
typedef _MalloptDart = int Function(int param, int value);
typedef _MallocTrimNative = ffi.Int32 Function(ffi.Size pad);
typedef _MallocTrimDart = int Function(int pad);

_MallocTrimDart? _mallocTrim;
DateTime? _lastTrimAt;

void initLinuxMemoryTuning() {
  if (!Platform.isLinux) return;
  try {
    final libc = ffi.DynamicLibrary.open('libc.so.6');
    final mallopt = libc.lookupFunction<_MalloptNative, _MalloptDart>('mallopt');
    // M_ARENA_MAX = -8, M_TRIM_THRESHOLD = -1, M_MMAP_THRESHOLD = -3
    mallopt(-8, 2);
    mallopt(-1, 1024 * 1024);
    mallopt(-3, 256 * 1024);
    _mallocTrim =
        libc.lookupFunction<_MallocTrimNative, _MallocTrimDart>('malloc_trim');
  } catch (_) {}
}

void trimLinuxMemory() {
  if (!Platform.isLinux) return;
  final trim = _mallocTrim;
  if (trim == null) return;
  final now = DateTime.now();
  if (_lastTrimAt != null && now.difference(_lastTrimAt!).inSeconds < 5) {
    return;
  }
  _lastTrimAt = now;
  try {
    trim(0);
  } catch (_) {}
}

