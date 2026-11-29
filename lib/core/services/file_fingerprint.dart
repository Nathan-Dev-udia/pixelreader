import 'dart:io';
import 'dart:math' as math;

const int _chunkBytes = 65536;
const int _mask32 = 0xFFFFFFFF;

/// Calcula uma assinatura rápida do arquivo combinando tamanho + hash dos
/// primeiros 64 KB e dos últimos 64 KB. Permite reconhecer um livro mesmo
/// depois de movido para outra pasta ou após limpar e reescanear a biblioteca.
String? computeFileFingerprintSync(File file) {
  RandomAccessFile? raf;
  try {
    final length = file.lengthSync();
    if (length <= 0) return null;

    raf = file.openSync(mode: FileMode.read);
    final headCount = math.min(length, _chunkBytes);
    final head = raf.readSync(headCount);

    List<int> tail = const <int>[];
    if (length > _chunkBytes) {
      final tailStart = math.max(0, length - _chunkBytes);
      raf.setPositionSync(tailStart);
      tail = raf.readSync(length - tailStart);
    }

    var h1 = 0x811C9DC5;
    var h2 = 0x9E3779B9;

    void feed(List<int> bytes, int salt) {
      h1 = ((h1 ^ salt) * 0x01000193) & _mask32;
      h2 = (((h2 << 5) ^ (h2 >>> 2)) + salt) & _mask32;
      for (var i = 0; i < bytes.length; i++) {
        final b = bytes[i];
        h1 = ((h1 ^ b) * 0x01000193) & _mask32;
        h2 = ((h2 * 33) ^ (b + i)) & _mask32;
      }
    }

    feed(head, 0x1F2E3D4C);
    if (tail.isNotEmpty) {
      feed(tail, 0x5A6B7C8D);
    }

    final sizeHex = length.toRadixString(16);
    final h1Hex = h1.toRadixString(16).padLeft(8, '0');
    final h2Hex = h2.toRadixString(16).padLeft(8, '0');
    return '${sizeHex}_$h1Hex$h2Hex';
  } on FileSystemException {
    return null;
  } finally {
    try {
      raf?.closeSync();
    } catch (_) {
    }
  }
}
