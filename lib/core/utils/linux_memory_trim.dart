import 'linux_memory_trim_stub.dart'
    if (dart.library.io) 'linux_memory_trim_io.dart' as impl;

/// Configures glibc malloc arena/trim thresholds on Linux. No-op elsewhere.
void initLinuxMemoryTuning() => impl.initLinuxMemoryTuning();

/// Releases freed heap pages from glibc arenas back to the OS on Linux.
void trimLinuxMemory() => impl.trimLinuxMemory();

