import 'package:flutter_test/flutter_test.dart';

import 'package:pixelreader/core/services/external_file_intent_service.dart';

void main() {
  group('ExternalOpenFileRequest', () {
    test('parses valid PDF and EPUB payloads and rejects invalid ones', () {
      final pdf = ExternalOpenFileRequest.fromMap(<String, dynamic>{
        'path': '/data/user/0/com.ondapixel.pixelreader/cache/external_books/1_livro.pdf',
        'title': 'Livro PDF',
        'fileSize': 2048,
        'modifiedAt': 1700000000000,
      });
      expect(pdf, isNotNull);
      expect(pdf!.isPdf, isTrue);
      expect(pdf.isEpub, isFalse);
      expect(pdf.title, 'Livro PDF');
      expect(pdf.fileSize, 2048);

      final epub = ExternalOpenFileRequest.fromMap(<String, dynamic>{
        'path': '/cache/external_books/2_historia.EPUB',
        'title': '  ',
        'fileSize': 1024,
      });
      expect(epub, isNotNull);
      expect(epub!.isEpub, isTrue);
      expect(epub.isPdf, isFalse);
      expect(epub.title, 'Documento');

      expect(ExternalOpenFileRequest.fromMap(null), isNull);
      expect(ExternalOpenFileRequest.fromMap(<String, dynamic>{}), isNull);
      expect(
        ExternalOpenFileRequest.fromMap(<String, dynamic>{'path': '  '}),
        isNull,
      );
    });
  });
}
