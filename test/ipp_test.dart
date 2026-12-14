import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/services/ipp.dart';

/// يبني رد IPP بسيط كما ترسله طابعة حقيقية.
Uint8List fakePrinterResponse({int status = 0}) {
  final b = BytesBuilder();
  void attr(int tag, String name, List<int> value) {
    b.addByte(tag);
    b.add([name.length >> 8, name.length & 0xff]);
    b.add(utf8.encode(name));
    b.add([value.length >> 8, value.length & 0xff]);
    b.add(value);
  }

  b.add([2, 0, status >> 8, status & 0xff, 0, 0, 0, 1]);
  b.addByte(IppTag.operation);
  attr(IppTag.charset, 'attributes-charset', utf8.encode('utf-8'));
  b.addByte(IppTag.printer);
  attr(IppTag.textWithoutLanguage, 'printer-make-and-model', utf8.encode('HP Test 123'));
  attr(IppTag.enumeration, 'printer-state', [0, 0, 0, 3]);
  attr(IppTag.mimeMediaType, 'document-format-supported', utf8.encode('application/pdf'));
  attr(IppTag.mimeMediaType, '', utf8.encode('image/jpeg'));
  attr(IppTag.keyword, 'sides-supported', utf8.encode('one-sided'));
  attr(IppTag.keyword, '', utf8.encode('two-sided-long-edge'));
  attr(IppTag.keyword, 'media-supported', utf8.encode('iso_a4_210x297mm'));
  attr(IppTag.keyword, 'print-color-mode-supported', utf8.encode('monochrome'));
  // rangeOfInteger 1..99
  attr(0x33, 'copies-supported', [0, 0, 0, 1, 0, 0, 0, 99]);
  // collection (should be skipped safely)
  attr(0x34, 'media-col-default', []);
  attr(0x4A, '', utf8.encode('media-size'));
  attr(0x37, '', []);
  attr(IppTag.nameWithoutLanguage, 'marker-names', utf8.encode('Black'));
  attr(IppTag.integer, 'marker-levels', [0, 0, 0, 42]);
  b.addByte(IppTag.end);
  return b.toBytes();
}

void main() {
  test('request builder encodes header, groups and multi-values', () {
    final r = IppRequestBuilder(IppOp.getPrinterAttributes, 7)
      ..add(IppTag.operation, IppTag.charset, 'attributes-charset', ['utf-8'])
      ..add(IppTag.operation, IppTag.keyword, 'requested-attributes', ['a', 'bb'])
      ..add(IppTag.job, IppTag.integer, 'copies', [3]);
    final bytes = r.build();
    expect(bytes.sublist(0, 8), [2, 0, 0, 0x0B, 0, 0, 0, 7]);
    expect(bytes[8], IppTag.operation);
    expect(bytes.last, IppTag.end);
    // القيمة الإضافية يكون اسمها بطول صفر.
    final s = latin1.decode(bytes);
    expect(s.contains('requested-attributes'), isTrue);
    final idxBb = s.indexOf('bb');
    expect(bytes[idxBb - 5], IppTag.keyword);
    expect(bytes[idxBb - 4], 0);
    expect(bytes[idxBb - 3], 0);
    // copies = 3 كعدد صحيح 4 بايت
    final idxCopies = s.indexOf('copies') + 'copies'.length;
    expect(bytes.sublist(idxCopies, idxCopies + 6), [0, 4, 0, 0, 0, 3]);
  });

  test('response parser reads values, multi-values and skips collections', () {
    final r = parseIppResponse(fakePrinterResponse());
    expect(r.ok, isTrue);
    final caps = PrinterCapabilities.fromResponse(r);
    expect(caps.name, 'HP Test 123');
    expect(caps.supportsPdf, isTrue);
    expect(caps.supportsJpeg, isTrue);
    expect(caps.supportsDuplex, isTrue);
    expect(caps.supportsColor, isFalse);
    expect(caps.state, 3);
    expect(caps.copiesMax, 99);
    expect(caps.markerNames, ['Black']);
    expect(caps.markerLevels, [42]);
  });

  test('error status is reported', () {
    final r = parseIppResponse(fakePrinterResponse(status: 0x040A));
    expect(r.ok, isFalse);
    expect(r.statusText, contains('غير مدعومة'));
  });

  test('client talks to a fake IPP printer over HTTP', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = <Uint8List>[];
    server.listen((req) async {
      final body = await req.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d));
      received.add(body.toBytes());
      expect(req.headers.contentType?.mimeType, 'application/ipp');
      req.response.headers.contentType = ContentType('application', 'ipp');
      req.response.add(fakePrinterResponse());
      await req.response.close();
    });

    final uri = Uri.parse('ipp://127.0.0.1:${server.port}/ipp/print');
    final client = IppClient(uri);
    final caps = await client.getCapabilities();
    expect(caps.supportsPdf, isTrue);

    final doc = Uint8List.fromList(utf8.encode('%PDF-1.4 fake'));
    await client.printDocument(doc,
        format: 'application/pdf',
        sides: 'two-sided-long-edge',
        media: 'iso_a4_210x297mm',
        copies: 2,
        monochrome: true,
        caps: caps);

    final printReq = received.last;
    expect(printReq[3], IppOp.printJob);
    final text = latin1.decode(printReq);
    expect(text.contains('two-sided-long-edge'), isTrue);
    expect(text.contains('iso_a4_210x297mm'), isTrue);
    expect(text.contains('monochrome'), isTrue);
    expect(text.contains('ipp://127.0.0.1:${server.port}/ipp/print'), isTrue);
    // المستند يأتي مباشرة بعد end-of-attributes.
    final endIdx = printReq.length - doc.length - 1;
    expect(printReq[endIdx], IppTag.end);
    expect(printReq.sublist(endIdx + 1), doc);
    await server.close(force: true);
  });

  test('unsupported values are dropped using capabilities', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Uint8List? last;
    server.listen((req) async {
      last = (await req.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d))).toBytes();
      req.response.add(fakePrinterResponse());
      await req.response.close();
    });
    final client = IppClient(Uri.parse('ipp://127.0.0.1:${server.port}/ipp/print'));
    final caps = await client.getCapabilities();
    await client.printDocument(Uint8List(4),
        format: 'application/pdf',
        sides: 'two-sided-short-edge', // not in sides-supported
        media: 'iso_a3_297x420mm', // not supported
        caps: caps);
    final text = latin1.decode(last!);
    expect(text.contains('two-sided-short-edge'), isFalse);
    expect(text.contains('iso_a3'), isFalse);
    await server.close(force: true);
  });

  test('unreachable printer gives a friendly error', () async {
    final client = IppClient(Uri.parse('ipp://127.0.0.1:1/ipp/print'),
        timeout: const Duration(seconds: 3));
    await expectLater(client.getCapabilities(), throwsA(isA<IppException>()));
  });
}
