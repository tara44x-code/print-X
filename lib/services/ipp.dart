import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// عميل IPP مبسط (Internet Printing Protocol) للطباعة المباشرة عبر الشبكة
/// بدون برامج تعريف. يدعم Get-Printer-Attributes و Print-Job.
class IppTag {
  static const operation = 0x01;
  static const job = 0x02;
  static const end = 0x03;
  static const printer = 0x04;
  static const unsupported = 0x05;

  static const integer = 0x21;
  static const boolean = 0x22;
  static const enumeration = 0x23;
  static const textWithoutLanguage = 0x41;
  static const nameWithoutLanguage = 0x42;
  static const keyword = 0x44;
  static const uri = 0x45;
  static const charset = 0x47;
  static const naturalLanguage = 0x48;
  static const mimeMediaType = 0x49;
}

class IppOp {
  static const printJob = 0x0002;
  static const getPrinterAttributes = 0x000B;
}

class IppAttribute {
  IppAttribute(this.tag, this.name, this.values);
  final int tag;
  final String name;
  final List<Object> values;
}

/// يبني رسالة IPP كاملة (بدون بيانات المستند).
class IppRequestBuilder {
  IppRequestBuilder(this.operation, this.requestId);
  final int operation;
  final int requestId;
  final _groups = <int, List<IppAttribute>>{};

  void add(int group, int tag, String name, List<Object> values) {
    _groups.putIfAbsent(group, () => []).add(IppAttribute(tag, name, values));
  }

  Uint8List build() {
    final b = BytesBuilder();
    b.add([0x02, 0x00]); // IPP 2.0
    b.add(_u16(operation));
    b.add(_u32(requestId));
    final order = _groups.keys.toList()..sort();
    for (final g in order) {
      b.addByte(g);
      for (final a in _groups[g]!) {
        for (var i = 0; i < a.values.length; i++) {
          b.addByte(a.tag);
          final name = i == 0 ? utf8.encode(a.name) : <int>[];
          b.add(_u16(name.length));
          b.add(name);
          final v = _encodeValue(a.tag, a.values[i]);
          b.add(_u16(v.length));
          b.add(v);
        }
      }
    }
    b.addByte(IppTag.end);
    return b.toBytes();
  }

  static List<int> _encodeValue(int tag, Object value) {
    switch (tag) {
      case IppTag.integer:
      case IppTag.enumeration:
        return _u32(value as int);
      case IppTag.boolean:
        return [(value as bool) ? 1 : 0];
      default:
        return utf8.encode(value.toString());
    }
  }
}

List<int> _u16(int v) => [(v >> 8) & 0xff, v & 0xff];
List<int> _u32(int v) =>
    [(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

class IppResponse {
  IppResponse(this.statusCode, this.requestId, this.attributes);
  final int statusCode;
  final int requestId;

  /// كل السمات من كل المجموعات (الاسم ← القيم).
  final Map<String, List<Object>> attributes;

  bool get ok => statusCode < 0x0100;

  List<String> strings(String name) =>
      (attributes[name] ?? const []).whereType<String>().toList();

  int? integer(String name) {
    final v = attributes[name];
    if (v == null || v.isEmpty) return null;
    final first = v.first;
    return first is int ? first : null;
  }

  String get statusText => switch (statusCode) {
        0x0000 => 'تم',
        0x0001 || 0x0002 => 'تم مع ملاحظات',
        0x0400 => 'طلب غير صالح',
        0x0401 => 'ممنوع',
        0x0403 => 'غير مسموح',
        0x0406 => 'غير موجود',
        0x040A => 'صيغة المستند غير مدعومة',
        0x040B => 'قيمة إعداد غير مدعومة',
        0x0500 => 'خطأ داخلي في الطابعة',
        0x0506 => 'الطابعة مشغولة',
        0x0507 => 'الطابعة متوقفة',
        _ => 'رمز 0x${statusCode.toRadixString(16).padLeft(4, '0')}',
      };
}

/// تحليل رد IPP. يتحمل المجموعات المتداخلة (collections) دون أن يتعطل.
IppResponse parseIppResponse(Uint8List data) {
  if (data.length < 8) {
    throw const FormatException('رد IPP قصير جداً');
  }
  final bd = ByteData.sublistView(data);
  final status = bd.getUint16(2);
  final reqId = bd.getUint32(4);
  final attrs = <String, List<Object>>{};
  var pos = 8;
  String? last;
  while (pos < data.length) {
    final tag = data[pos++];
    if (tag == IppTag.end) break;
    if (tag < 0x10) {
      last = null;
      continue;
    }
    if (pos + 2 > data.length) break;
    final nameLen = bd.getUint16(pos);
    pos += 2;
    if (pos + nameLen + 2 > data.length) break;
    final name = utf8.decode(data.sublist(pos, pos + nameLen),
        allowMalformed: true);
    pos += nameLen;
    final valLen = bd.getUint16(pos);
    pos += 2;
    if (pos + valLen > data.length) break;
    final raw = data.sublist(pos, pos + valLen);
    pos += valLen;

    // سمات داخل collection نتجاهلها (لا تحتاجها الطباعة البسيطة).
    if (tag == 0x34 || tag == 0x37 || tag == 0x4A) {
      continue;
    }

    Object value;
    if ((tag == IppTag.integer || tag == IppTag.enumeration) && valLen == 4) {
      value = ByteData.sublistView(raw).getInt32(0);
    } else if (tag == IppTag.boolean && valLen == 1) {
      value = raw[0] != 0;
    } else if (tag >= 0x40 && tag <= 0x4F) {
      value = utf8.decode(raw, allowMalformed: true);
    } else {
      value = raw;
    }

    if (name.isNotEmpty) {
      last = name;
      attrs.putIfAbsent(name, () => []).add(value);
    } else if (last != null) {
      attrs[last]!.add(value);
    }
  }
  return IppResponse(status, reqId, attrs);
}

/// قدرات الطابعة كما تعلنها هي.
class PrinterCapabilities {
  PrinterCapabilities({
    required this.name,
    required this.formats,
    required this.sides,
    required this.media,
    required this.colorModes,
    required this.state,
    required this.stateReasons,
    this.copiesMax,
    this.markerNames = const [],
    this.markerLevels = const [],
  });

  final String name;
  final List<String> formats;
  final List<String> sides;
  final List<String> media;
  final List<String> colorModes;
  final int? state;
  final List<String> stateReasons;
  final int? copiesMax;
  final List<String> markerNames;
  final List<int> markerLevels;

  bool get supportsPdf => formats.contains('application/pdf');
  bool get supportsJpeg => formats.contains('image/jpeg');
  bool get supportsDuplex => sides.any((s) => s.startsWith('two-sided'));
  bool get supportsColor => colorModes.contains('color');

  String get stateText => switch (state) {
        3 => 'جاهزة',
        4 => 'تطبع الآن',
        5 => 'متوقفة',
        _ => 'غير معروفة',
      };

  factory PrinterCapabilities.fromResponse(IppResponse r) =>
      PrinterCapabilities(
        name: r.strings('printer-make-and-model').firstOrNull ??
            r.strings('printer-name').firstOrNull ??
            'طابعة',
        formats: r.strings('document-format-supported'),
        sides: r.strings('sides-supported'),
        media: r.strings('media-supported'),
        colorModes: r.strings('print-color-mode-supported'),
        state: r.integer('printer-state'),
        stateReasons: r.strings('printer-state-reasons'),
        copiesMax: _rangeUpper(r.attributes['copies-supported']),
        markerNames: r.strings('marker-names'),
        markerLevels:
            (r.attributes['marker-levels'] ?? const []).whereType<int>().toList(),
      );

  static int? _rangeUpper(List<Object>? v) {
    if (v == null || v.isEmpty) return null;
    final raw = v.first;
    if (raw is Uint8List && raw.length == 8) {
      return ByteData.sublistView(raw).getInt32(4);
    }
    return null;
  }
}

class IppException implements Exception {
  IppException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// عميل IPP لطابعة واحدة.
class IppClient {
  IppClient(this.printerUri, {this.timeout = const Duration(seconds: 20)});

  /// مثل ipp://192.168.1.20:631/ipp/print
  final Uri printerUri;
  final Duration timeout;
  static int _reqId = 1;

  Uri get _httpUri => printerUri.replace(
        scheme: printerUri.scheme == 'ipps' ? 'https' : 'http',
        port: printerUri.hasPort ? printerUri.port : 631,
      );

  Future<IppResponse> _send(Uint8List message, [Uint8List? document]) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      // الطابعات بالشبكة المنزلية تستخدم شهادات ذاتية التوقيع.
      ..badCertificateCallback = (cert, host, port) => true;
    try {
      final req = await client.postUrl(_httpUri).timeout(timeout);
      req.headers.contentType = ContentType('application', 'ipp');
      req.contentLength = message.length + (document?.length ?? 0);
      req.add(message);
      if (document != null) req.add(document);
      final res = await req.close().timeout(
          document == null ? timeout : timeout * 6);
      final body = await res
          .fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d))
          .timeout(timeout);
      if (res.statusCode != 200) {
        throw IppException('الطابعة ردت بخطأ HTTP ${res.statusCode}');
      }
      return parseIppResponse(body.toBytes());
    } on SocketException catch (e) {
      throw IppException('تعذر الاتصال بالطابعة: ${e.message}');
    } on TimeoutException {
      throw IppException('انتهت مهلة الاتصال بالطابعة');
    } on HandshakeException {
      throw IppException('فشل الاتصال الآمن بالطابعة');
    } finally {
      client.close(force: true);
    }
  }

  IppRequestBuilder _base(int op) {
    final b = IppRequestBuilder(op, _reqId++);
    b.add(IppTag.operation, IppTag.charset, 'attributes-charset', ['utf-8']);
    b.add(IppTag.operation, IppTag.naturalLanguage,
        'attributes-natural-language', ['en']);
    b.add(IppTag.operation, IppTag.uri, 'printer-uri', [printerUri.toString()]);
    return b;
  }

  Future<PrinterCapabilities> getCapabilities() async {
    final b = _base(IppOp.getPrinterAttributes);
    b.add(IppTag.operation, IppTag.keyword, 'requested-attributes', [
      'printer-name',
      'printer-make-and-model',
      'printer-state',
      'printer-state-reasons',
      'document-format-supported',
      'sides-supported',
      'media-supported',
      'print-color-mode-supported',
      'copies-supported',
      'marker-names',
      'marker-levels',
    ]);
    final r = await _send(b.build());
    if (!r.ok) throw IppException('الطابعة رفضت الطلب: ${r.statusText}');
    return PrinterCapabilities.fromResponse(r);
  }

  /// يرسل مستنداً للطباعة. القيم غير المدعومة تُحذف قبل الإرسال.
  Future<IppResponse> printDocument(
    Uint8List document, {
    required String format,
    String jobName = 'Print-X',
    String? sides,
    String? media,
    int copies = 1,
    bool? monochrome,
    PrinterCapabilities? caps,
  }) async {
    final b = _base(IppOp.printJob);
    b.add(IppTag.operation, IppTag.nameWithoutLanguage,
        'requesting-user-name', ['Print-X']);
    b.add(IppTag.operation, IppTag.nameWithoutLanguage, 'job-name',
        [jobName.isEmpty ? 'Print-X' : jobName]);
    b.add(IppTag.operation, IppTag.mimeMediaType, 'document-format', [format]);

    if (sides != null && (caps == null || caps.sides.contains(sides))) {
      b.add(IppTag.job, IppTag.keyword, 'sides', [sides]);
    }
    if (media != null && (caps == null || caps.media.contains(media))) {
      b.add(IppTag.job, IppTag.keyword, 'media', [media]);
    }
    if (copies > 1) {
      b.add(IppTag.job, IppTag.integer, 'copies', [copies]);
    }
    if (monochrome != null &&
        (caps == null || caps.colorModes.contains('monochrome'))) {
      b.add(IppTag.job, IppTag.keyword, 'print-color-mode',
          [monochrome ? 'monochrome' : 'color']);
    }
    final r = await _send(b.build(), document);
    if (!r.ok) throw IppException('لم تقبل الطابعة المهمة: ${r.statusText}');
    return r;
  }
}
