import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Grupo de idioma exibido no seletor de vozes.
enum TtsLanguageGroup {
  ptBr('pt-BR', 'Português (BR)'),
  ptPt('pt-PT', 'Português (PT)'),
  en('en', 'Inglês'),
  es('es', 'Espanhol'),
  other('other', 'Outros');

  const TtsLanguageGroup(this.key, this.label);

  final String key;
  final String label;

  static TtsLanguageGroup fromLocale(String locale) {
    final normalized = locale.trim().toLowerCase().replaceAll('_', '-');
    if (normalized.startsWith('pt-br')) return TtsLanguageGroup.ptBr;
    if (normalized.startsWith('pt-pt') || normalized == 'pt') {
      return TtsLanguageGroup.ptPt;
    }
    if (normalized.startsWith('pt')) return TtsLanguageGroup.ptBr;
    if (normalized.startsWith('en')) return TtsLanguageGroup.en;
    if (normalized.startsWith('es')) return TtsLanguageGroup.es;
    return TtsLanguageGroup.other;
  }
}

/// Definição de uma voz neural online da Microsoft Edge Read Aloud.
class EdgeVoiceSpec {
  const EdgeVoiceSpec({
    required this.id,
    required this.name,
    required this.locale,
    required this.languageGroup,
    required this.description,
  });

  final String id;
  final String name;
  final String locale;
  final TtsLanguageGroup languageGroup;
  final String description;
}

/// Catálogo curado de vozes Microsoft Edge Neural gratuitas (requer internet).
const List<EdgeVoiceSpec> kEdgeTtsVoices = <EdgeVoiceSpec>[
  EdgeVoiceSpec(
    id: 'pt-BR-FranciscaNeural',
    name: 'Francisca (Microsoft)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Feminina • Narração natural e fluida',
  ),
  EdgeVoiceSpec(
    id: 'pt-BR-AntonioNeural',
    name: 'Antonio (Microsoft)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Masculina • Voz grave e natural',
  ),
  EdgeVoiceSpec(
    id: 'pt-BR-ThalitaMultilingualNeural',
    name: 'Thalita (Microsoft)',
    locale: 'pt-BR',
    languageGroup: TtsLanguageGroup.ptBr,
    description: 'Feminina • Expressiva e multilíngue',
  ),
  EdgeVoiceSpec(
    id: 'pt-PT-RaquelNeural',
    name: 'Raquel (Microsoft)',
    locale: 'pt-PT',
    languageGroup: TtsLanguageGroup.ptPt,
    description: 'Feminina • Português de Portugal',
  ),
  EdgeVoiceSpec(
    id: 'pt-PT-DuarteNeural',
    name: 'Duarte (Microsoft)',
    locale: 'pt-PT',
    languageGroup: TtsLanguageGroup.ptPt,
    description: 'Masculina • Português de Portugal',
  ),
  EdgeVoiceSpec(
    id: 'en-US-AriaNeural',
    name: 'Aria (Microsoft)',
    locale: 'en-US',
    languageGroup: TtsLanguageGroup.en,
    description: 'Feminina • Inglês americano natural',
  ),
  EdgeVoiceSpec(
    id: 'en-US-GuyNeural',
    name: 'Guy (Microsoft)',
    locale: 'en-US',
    languageGroup: TtsLanguageGroup.en,
    description: 'Masculina • Inglês americano natural',
  ),
  EdgeVoiceSpec(
    id: 'en-US-EmmaMultilingualNeural',
    name: 'Emma (Microsoft)',
    locale: 'en-US',
    languageGroup: TtsLanguageGroup.en,
    description: 'Feminina • Multilíngue',
  ),
  EdgeVoiceSpec(
    id: 'es-ES-ElviraNeural',
    name: 'Elvira (Microsoft)',
    locale: 'es-ES',
    languageGroup: TtsLanguageGroup.es,
    description: 'Feminina • Espanhol natural',
  ),
  EdgeVoiceSpec(
    id: 'es-ES-AlvaroNeural',
    name: 'Alvaro (Microsoft)',
    locale: 'es-ES',
    languageGroup: TtsLanguageGroup.es,
    description: 'Masculina • Espanhol natural',
  ),
];

/// Cliente leve para síntese com as vozes neurais online do Microsoft Edge.
/// Não possui custo, mas exige conexão com a internet durante a leitura.
class EdgeTtsClient {
  const EdgeTtsClient._();

  static const String _trustedClientToken = '6A5AA1D4EAFF4E9FB37E23D68491D6F4';
  static const String _chromiumFullVersion = '143.0.3650.75';
  static const String _chromiumMajorVersion = '143';
  static const String _secMsGecVersion = '2-$_chromiumFullVersion';
  static const String _httpsUpgradeUrl =
      'https://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1';

  static const int _winEpochSeconds = 11644473600;
  static const int _u32Mask = 0xFFFFFFFF;

  static const List<int> _sha256Initial = <int>[
    0x6A09E667,
    0xBB67AE85,
    0x3C6EF372,
    0xA54FF53A,
    0x510E527F,
    0x9B05688C,
    0x1F83D9AB,
    0x5BE0CD19,
  ];
  static const List<int> _sha256State = <int>[
    0xFD9FBEA2,
    0x91243CE7,
    0xBE499094,
    0xCD2E1E0A,
    0x6C006F49,
    0x04BD35AB,
    0xFEB0A7E4,
    0x03EFFBD2,
  ];
  static const List<int> _sha256Schedule = <int>[
    0xEB24BF9E,
    0x1558691F,
    0xA0C09EE2,
    0x0CFA32BA,
    0xA622EE8C,
    0xD1DD9491,
    0xC0DD25A0,
    0xF9E70AB6,
    0xF0C31573,
    0x7058CE4E,
    0x7188E606,
    0x00E5AB33,
    0xD258B060,
    0x72766564,
  ];
  static const List<int> _sha256RoundConstants = <int>[
    0x428A2F98,
    0x71374491,
    0xB5C0FBCF,
    0xE9B5DBA5,
    0x3956C25B,
    0x59F111F1,
    0x923F82A4,
    0xAB1C5ED5,
    0xD807AA98,
    0x12835B01,
    0x243185BE,
    0x550C7DC3,
    0x72BE5D74,
    0x80DEB1FE,
    0x9BDC06A7,
    0xC19BF174,
    0xE49B69C1,
    0xEFBE4786,
    0x0FC19DC6,
    0x240CA1CC,
    0x2DE92C6F,
    0x4A7484AA,
    0x5CB0A9DC,
    0x76F988DA,
    0x983E5152,
    0xA831C66D,
    0xB00327C8,
    0xBF597FC7,
    0xC6E00BF3,
    0xD5A79147,
    0x06CA6351,
    0x14292967,
    0x27B70A85,
    0x2E1B2138,
    0x4D2C6DFC,
    0x53380D13,
    0x650A7354,
    0x766A0ABB,
    0x81C2C92E,
    0x92722C85,
    0xA2BFE8A1,
    0xA81A664B,
    0xC24B8B70,
    0xC76C51A3,
    0xD192E819,
    0xD6990624,
    0xF40E3585,
    0x106AA070,
    0x19A4C116,
    0x1E376C08,
    0x2748774C,
    0x34B0BCB5,
    0x391C0CB3,
    0x4ED8AA4A,
    0x5B9CCA4F,
    0x682E6FF3,
    0x748F82EE,
    0x78A5636F,
    0x84C87814,
    0x8CC70208,
    0x90BEFFFA,
    0xA4506CEB,
    0xBEF9A3F7,
    0xC67178F2,
  ];
  static const int _sha256Adjustment = 0xC9DC06A7;
  static const int _sha256Sigma0Adjustment = 0x059C0B80;
  static const int _sha256Sigma1Adjustment = 0x000B92C0;

  static const List<(int, int)> _cs64Coefficients = <(int, int)>[
    (0xE82E91B1, 0xB32700D0),
    (0x44DE24C6, 0x88DFF51D),
    (0x3BEB65BC, 0x29514038),
    (0xC89C5933, 0xB328CBDF),
    (0x8D1EC211, 0xD405B4D5),
    (0x314EF5D5, 0x26E55F3C),
    (0xE92491B1, 0x607801C6),
    (0xF0A5B9D5, 0x82B2C1FB),
    (0x06064CF3, 0xFA51A3DA),
    (0xDA79FA60, 0x207CC464),
    (0xBED20560, 0x3C3C74F3),
    (0x89F9C9F8, 0xD2D14B61),
    (0x35FA38C6, 0xBB04A2C1),
    (0xCB49E3C6, 0xC5626167),
  ];
  static const int _cs64Factor = 0x82893933;
  static const int _cs64Adjustment0 = 0xF2F90B1A;
  static const int _cs64Adjustment1 = 0x0B1A0000;

  static int _rotr32(int value, int shift) {
    final v = value & _u32Mask;
    return ((v >>> shift) | (v << (32 - shift))) & _u32Mask;
  }

  static int _rol16(int value) {
    final v = value & _u32Mask;
    return ((v << 16) | (v >>> 16)) & _u32Mask;
  }

  static int _sigma0(int value) {
    return (_rotr32(value, 7) ^ _rotr32(value, 18) ^ ((value & _u32Mask) >>> 3)) &
        _u32Mask;
  }

  static int _sigma1(int value) {
    return (_rotr32(value, 17) ^
            _rotr32(value, 19) ^
            ((value & _u32Mask) >>> 10)) &
        _u32Mask;
  }

  static List<int> _sha256Rounds(
    List<int> state,
    List<int> words, {
    int firstRound = 0,
  }) {
    var a = state[0];
    var b = state[1];
    var c = state[2];
    var d = state[3];
    var e = state[4];
    var f = state[5];
    var g = state[6];
    var h = state[7];

    for (var i = firstRound; i < 64; i++) {
      final k = (firstRound == 14 && i == 14)
          ? _sha256Adjustment
          : _sha256RoundConstants[i];
      final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final ch = (e & f) ^ ((~e & _u32Mask) & g);
      final temp1 = (h + s1 + ch + k + words[i]) & _u32Mask;
      final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & _u32Mask;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & _u32Mask;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & _u32Mask;
    }

    return <int>[a, b, c, d, e, f, g, h];
  }

  static void _expandSha256Schedule(List<int> words, [int firstWord = 16]) {
    for (var i = firstWord; i < 64; i++) {
      final s1 = _sigma1(words[i - 2]);
      final s0 = _sigma0(words[i - 15]);
      words.add((s1 + words[i - 7] + s0 + words[i - 16]) & _u32Mask);
    }
  }

  static List<int> _sha256Init(Uint8List prefix7) {
    final w14 = (prefix7[0] << 16) | (prefix7[1] << 8) | prefix7[2];
    final w15 = (prefix7[3] << 24) |
        (prefix7[4] << 16) |
        (prefix7[5] << 8) |
        prefix7[6];
    final words = <int>[...List<int>.filled(14, 0), w14, w15];

    for (var i = 16; i < 30; i++) {
      var val = _sha256Schedule[i - 16];
      if (i - 2 >= 14) {
        val += i == 16
            ? (_sigma1(words[i - 2]) ^ _sha256Sigma1Adjustment)
            : _sigma1(words[i - 2]);
      }
      if (i - 7 >= 14) {
        val += words[i - 7];
      }
      if (i - 15 >= 14) {
        val += i == 29
            ? (_sigma0(words[i - 15]) ^ _sha256Sigma0Adjustment)
            : _sigma0(words[i - 15]);
      }
      words.add(val & _u32Mask);
    }
    words.add(
      (_sigma1(words[28]) +
              words[23] +
              _sigma0(words[15]) +
              words[14] +
              _sha256Adjustment -
              _sha256RoundConstants[14]) &
          _u32Mask,
    );
    _expandSha256Schedule(words, 31);
    final working = _sha256Rounds(_sha256State, words, firstRound: 14);
    return List<int>.generate(
      8,
      (i) => (_sha256Initial[i] + working[i]) & _u32Mask,
      growable: false,
    );
  }

  static Uint8List _sha256Digest(Uint8List data) {
    final length = 57 + data.length;
    final zeroPadLen = (55 - length) % 64;
    final positiveZeroPad = zeroPadLen < 0 ? zeroPadLen + 64 : zeroPadLen;
    final paddedBuilder = BytesBuilder(copy: false)
      ..add(data.sublist(7))
      ..addByte(0x80)
      ..add(Uint8List(positiveZeroPad));

    final bitLength = length * 8;
    final lenBytes = ByteData(8)..setUint64(0, bitLength, Endian.big);
    paddedBuilder.add(lenBytes.buffer.asUint8List());
    final padded = paddedBuilder.takeBytes();

    var state = _sha256Init(data.sublist(0, 7));
    final blockView = ByteData.sublistView(padded);
    for (var offset = 0; offset < padded.length; offset += 64) {
      final words = <int>[
        for (var j = 0; j < 16; j++)
          blockView.getUint32(offset + j * 4, Endian.big),
      ];
      _expandSha256Schedule(words);
      final working = _sha256Rounds(state, words);
      state = List<int>.generate(
        8,
        (i) => (state[i] + working[i]) & _u32Mask,
        growable: false,
      );
    }

    final out = ByteData(32);
    for (var i = 0; i < 8; i++) {
      out.setUint32(i * 4, state[i], Endian.big);
    }
    return out.buffer.asUint8List();
  }

  static List<int> _wordsLe4Even(Uint8List data) {
    final padLen = (-data.length) % 4;
    final posPad = padLen < 0 ? padLen + 4 : padLen;
    final padded = Uint8List(data.length + posPad)
      ..setAll(0, data);
    if (padded.isEmpty) return <int>[];
    final view = ByteData.sublistView(padded);
    final words = <int>[
      for (var i = 0; i < padded.length; i += 4)
        view.getUint32(i, Endian.little),
    ];
    if (words.length.isOdd) {
      words.add(0);
    }
    return words;
  }

  static (int, int) _cs64Digest(Uint8List data, Uint8List digest) {
    final digestView = ByteData.sublistView(digest);
    final keyA = digestView.getUint32(0, Endian.little) | 1;
    final keyB = digestView.getUint32(4, Endian.little) | 1;

    final factor0 = (BigInt.from(keyA) * BigInt.from(_cs64Factor)).toUnsigned(32).toInt();
    final factor1 = (BigInt.from(keyB) * BigInt.from(_cs64Factor)).toUnsigned(32).toInt();
    final factors = <int>[factor0, factor1];

    final terms = <int>[];
    final offsets = <int>[];
    for (var i = 0; i < _cs64Coefficients.length; i++) {
      final (coeff, off) = _cs64Coefficients[i];
      final val = (BigInt.from(coeff) * BigInt.from(factors[i % 2]))
          .toUnsigned(32)
          .toInt();
      terms.add(val);
      offsets.add(off);
    }

    final prefixed = Uint8List(data.length + 1)..setAll(1, data);
    final words = _wordsLe4Even(prefixed);
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final key = i.isEven ? keyA : keyB;
      var term = (BigInt.from(word) * BigInt.from(key)).toUnsigned(32).toInt();
      final mulConst = i.isEven ? 0xEF0569FB : 0xC31713DB;
      var offset = (BigInt.from(_rol16(word)) * BigInt.from(mulConst))
          .toUnsigned(32)
          .toInt();
      if (i == 0) {
        final adj = (BigInt.from(_cs64Adjustment0) * BigInt.from(factor0))
            .toUnsigned(32)
            .toInt();
        term = (term + adj) & _u32Mask;
        offset = (offset + _cs64Adjustment1) & _u32Mask;
      }
      terms.add(term);
      offsets.add(offset);
    }

    var swapAcc = 0;
    var swapLast = 0;
    var state = 0;
    var acc = 0;
    for (var i = 0; i < terms.length; i += 2) {
      final x = terms[i];
      final y = terms[i + 1];

      var t = _rol16((offsets[i] + x) & _u32Mask);
      var q = (BigInt.from(t) * BigInt.from(0x76F50F34)).toUnsigned(32).toInt();
      swapAcc = (swapAcc +
              ((BigInt.from(_rol16(q)) * BigInt.from(0xC3EFEA97) +
                      BigInt.from(q))
                  .toUnsigned(32)
                  .toInt())) &
          _u32Mask;

      t = _rol16((offsets[i + 1] + y) & _u32Mask);
      q = (BigInt.from(t) * BigInt.from(0x1881CE3C)).toUnsigned(32).toInt();
      swapLast = (BigInt.from(_rol16(q)) * BigInt.from(0x35BD1EC9) +
              BigInt.from(q))
          .toUnsigned(32)
          .toInt();
      swapAcc = (swapAcc + swapLast) & _u32Mask;

      state = ((BigInt.from(state) * BigInt.from(keyA) + BigInt.from(x))
              .toUnsigned(32)
              .toInt());
      state = (BigInt.from(_rol16(state)) * BigInt.from(0xCF98B111))
          .toUnsigned(32)
          .toInt();
      state = (BigInt.from(_rol16(state)) * BigInt.from(0x87085B9F))
          .toUnsigned(32)
          .toInt();
      state = (BigInt.from(_rol16(state)) * BigInt.from(0x12CEB96D))
          .toUnsigned(32)
          .toInt();
      state = (BigInt.from(_rol16(state)) * BigInt.from(0x257E1D83))
          .toUnsigned(32)
          .toInt();
      acc = (acc + state) & _u32Mask;

      t = (BigInt.from(state) * BigInt.from(keyB) + BigInt.from(y))
          .toUnsigned(32)
          .toInt();
      t = (BigInt.from(_rol16(t)) * BigInt.from(0xA27416F5))
          .toUnsigned(32)
          .toInt();
      t = (BigInt.from(_rol16(t)) * BigInt.from(0xD38396FF))
          .toUnsigned(32)
          .toInt();
      state = (BigInt.from(_rol16((BigInt.from(_rol16(t)) * BigInt.from(0x7C932B89)).toUnsigned(32).toInt())) *
              BigInt.from(0xBFA49F69))
          .toUnsigned(32)
          .toInt();
      acc = (acc + state) & _u32Mask;
    }

    return (swapLast ^ state, swapAcc ^ acc);
  }

  /// Gera o token `Sec-MS-GEC` v2 compatível com o protocolo Edge Read Aloud.
  static String generateSecMsGecV2({double? unixTimestamp}) {
    final nowSeconds =
        unixTimestamp ?? (DateTime.now().toUtc().millisecondsSinceEpoch / 1000.0);
    final roundedSeconds =
        ((nowSeconds + _winEpochSeconds).floor() ~/ 300) * 300;
    final windowsTicks = roundedSeconds * 10000000;
    final strToHash = '$windowsTicks$_trustedClientToken';
    final data = Uint8List.fromList(ascii.encode(strToHash));
    final digest = _sha256Digest(data);
    final (csA, csB) = _cs64Digest(data, digest);

    final csBytes = ByteData(8)
      ..setUint32(0, csA, Endian.little)
      ..setUint32(4, csB, Endian.little);
    final csHex = _toUpperHex(csBytes.buffer.asUint8List());
    final shaHex = _toUpperHex(digest);
    return '$csHex-$shaHex';
  }

  /// Converte IDs curtos (`pt-BR-FranciscaNeural`) para o identificador SSML
  /// exigido pelo Edge (`Microsoft Server Speech Text to Speech Voice (...)`).
  static String formatSsmlVoiceName(String voiceId) {
    final trimmed = voiceId.trim();
    if (trimmed.startsWith('Microsoft Server Speech Text to Speech Voice (')) {
      return trimmed;
    }
    final match = RegExp(
      r'^([a-z]{2,})-([A-Z]{2,})-(.+Neural)$',
    ).firstMatch(trimmed);
    if (match == null) return trimmed;
    final lang = match.group(1)!;
    var region = match.group(2)!;
    var name = match.group(3)!;
    final dashIndex = name.indexOf('-');
    if (dashIndex != -1) {
      region = '$region-${name.substring(0, dashIndex)}';
      name = name.substring(dashIndex + 1);
    }
    return 'Microsoft Server Speech Text to Speech Voice ($lang-$region, $name)';
  }

  static String _toUpperHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buffer.toString();
  }

  static String _randomHex(int byteCount) {
    final rand = Random.secure();
    final bytes = Uint8List(byteCount);
    for (var i = 0; i < byteCount; i++) {
      bytes[i] = rand.nextInt(256);
    }
    return _toUpperHex(bytes);
  }

  static String _escapeXml(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _formatRate(double rate) {
    final delta = ((rate.clamp(0.5, 2.0) - 1.0) * 100).round();
    return delta >= 0 ? '+$delta%' : '$delta%';
  }

  static String _formatPitch(double pitch) {
    final delta = ((pitch.clamp(0.7, 1.4) - 1.0) * 50).round();
    return delta >= 0 ? '+${delta}Hz' : '${delta}Hz';
  }

  static String _httpDateString() {
    final now = DateTime.now().toUtc();
    const weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${weekdays[now.weekday - 1]} ${months[now.month - 1]} '
        '${two(now.day)} ${now.year} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)} '
        'GMT+0000 (Coordinated Universal Time)';
  }

  /// Sintetiza [text] via Microsoft Edge Neural WebSocket e grava em [outputPath].
  static Future<String> synthesizeToMp3({
    required String text,
    required String voiceId,
    required double rate,
    required double pitch,
    required String outputPath,
  }) async {
    final connectionId = _randomHex(16).toLowerCase();
    final secMsGec = generateSecMsGecV2();
    final uri = Uri.parse(
      '$_httpsUpgradeUrl?TrustedClientToken=$_trustedClientToken'
      '&ConnectionId=$connectionId'
      '&Sec-MS-GEC=$secMsGec'
      '&Sec-MS-GEC-Version=$_secMsGecVersion',
    );

    final keyRand = Random.secure();
    final keyBytes = Uint8List.fromList(
      List<int>.generate(16, (_) => keyRand.nextInt(256)),
    );
    final wsKey = base64.encode(keyBytes);

    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    WebSocket? socket;
    try {
      final req = await httpClient.getUrl(uri).timeout(
        const Duration(seconds: 12),
      );
      req.headers.set('Connection', 'Upgrade');
      req.headers.set('Upgrade', 'websocket');
      req.headers.set('Sec-WebSocket-Key', wsKey);
      req.headers.set('Sec-WebSocket-Version', '13');
      req.headers.set('Pragma', 'no-cache');
      req.headers.set('Cache-Control', 'no-cache');
      req.headers.set(
        'Origin',
        'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
      );
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/$_chromiumMajorVersion.0.0.0 Safari/537.36 '
        'Edg/$_chromiumMajorVersion.0.0.0',
      );
      req.headers.set('Accept-Language', 'en-US,en;q=0.9');
      req.headers.set('Cookie', 'muid=${_randomHex(16)};');

      final response = await req.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.switchingProtocols) {
        await response.drain<void>();
        throw WebSocketException(
          'HTTP ${response.statusCode} ${response.reasonPhrase}',
        );
      }

      final rawSocket = await response.detachSocket();
      socket = WebSocket.fromUpgradedSocket(
        rawSocket,
        serverSide: false,
        compression: CompressionOptions.compressionOff,
      );

      final timestamp = _httpDateString();
      final configPayload =
          'X-Timestamp:$timestamp\r\n'
          'Content-Type:application/json; charset=utf-8\r\n'
          'Path:speech.config\r\n\r\n'
          '{"context":{"synthesis":{"audio":{"metadataoptions":'
          '{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},'
          '"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}\r\n';
      socket.add(configPayload);

      final requestId = _randomHex(16).toLowerCase();
      final escapedText = _escapeXml(text);
      final rateStr = _formatRate(rate);
      final pitchStr = _formatPitch(pitch);
      final ssmlVoice = formatSsmlVoiceName(voiceId);
      final ssml =
          "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
          "<voice name='$ssmlVoice'>"
          "<prosody pitch='$pitchStr' rate='$rateStr' volume='+0%'>$escapedText</prosody>"
          '</voice></speak>';

      final ssmlPayload =
          'X-RequestId:$requestId\r\n'
          'Content-Type:application/ssml+xml\r\n'
          'X-Timestamp:${timestamp}Z\r\n'
          'Path:ssml\r\n\r\n'
          '$ssml';
      socket.add(ssmlPayload);

      final audioBuffer = BytesBuilder(copy: false);
      final completer = Completer<void>();

      socket.listen(
        (dynamic message) {
          if (message is String) {
            if (message.contains('Path:turn.end') && !completer.isCompleted) {
              completer.complete();
            }
          } else if (message is List<int>) {
            final bytes = message is Uint8List
                ? message
                : Uint8List.fromList(message);
            if (bytes.length < 2) return;
            final headerLen = (bytes[0] << 8) | bytes[1];
            final headerEnd = 2 + headerLen;
            if (headerEnd <= bytes.length) {
              final headerText = ascii.decode(
                bytes.sublist(2, headerEnd),
                allowInvalid: true,
              );
              if (headerText.contains('Path:audio') && headerEnd < bytes.length) {
                audioBuffer.add(bytes.sublist(headerEnd));
              }
            }
          }
        },
        onError: (Object error) {
          if (!completer.isCompleted) {
            completer.completeError(error);
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        cancelOnError: true,
      );

      await completer.future.timeout(const Duration(seconds: 25));
      final audioBytes = audioBuffer.takeBytes();
      if (audioBytes.isEmpty) {
        throw Exception(
          'A voz online da Microsoft não retornou áudio para este trecho.',
        );
      }

      final file = File(outputPath);
      await file.parent.create(recursive: true);
      final part = File('$outputPath.part');
      await part.writeAsBytes(audioBytes, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await part.rename(outputPath);
      return outputPath;
    } on SocketException {
      throw Exception(
        'Sem conexão com a internet. Esta voz da Microsoft precisa de internet para funcionar.',
      );
    } on TimeoutException {
      throw Exception(
        'Tempo esgotado ao conectar à voz online da Microsoft. Verifique sua internet.',
      );
    } on WebSocketException catch (error) {
      throw Exception(
        'Não foi possível conectar ao servidor de voz da Microsoft (${error.message}). Verifique sua internet ou tente uma voz offline.',
      );
    } finally {
      try {
        await socket?.close();
      } catch (_) {
      }
      try {
        httpClient.close();
      } catch (_) {
      }
    }
  }
}
