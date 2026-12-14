import 'dart:io';

import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

/// طابعة مكتشفة على الشبكة (عبر الراوتر).
class NetPrinter {
  NetPrinter({
    required this.name,
    required this.host,
    required this.port,
    this.resourcePath = 'ipp/print',
    this.secure = false,
    this.protocol = 'ipp',
    this.txt = const {},
  });

  final String name;
  final String host;
  final int port;
  final String resourcePath;
  final bool secure;

  /// ipp أو raw (منفذ 9100) أو lpd
  final String protocol;
  final Map<String, String> txt;

  bool get canPrintDirect => protocol == 'ipp';

  String get model => txt['ty'] ?? txt['product']?.replaceAll(RegExp(r'[()]'), '') ?? '';

  bool? get advertisesDuplex =>
      txt.containsKey('Duplex') ? txt['Duplex'] == 'T' : null;

  bool? get advertisesColor =>
      txt.containsKey('Color') ? txt['Color'] == 'T' : null;

  Uri get uri => Uri(
        scheme: secure ? 'ipps' : 'ipp',
        host: host,
        port: port,
        path: resourcePath.startsWith('/') ? resourcePath : '/$resourcePath',
      );

  String get key => '$protocol://$host:$port/$resourcePath';

  Map<String, Object> toJson() => {
        'name': name,
        'host': host,
        'port': port,
        'rp': resourcePath,
        'secure': secure,
        'protocol': protocol,
      };

  static NetPrinter? fromJson(Map<String, dynamic> j) {
    try {
      return NetPrinter(
        name: j['name'] as String,
        host: j['host'] as String,
        port: j['port'] as int,
        resourcePath: j['rp'] as String? ?? 'ipp/print',
        secure: j['secure'] as bool? ?? false,
        protocol: j['protocol'] as String? ?? 'ipp',
      );
    } catch (_) {
      return null;
    }
  }

  /// طابعة مضافة يدوياً بعنوان IP.
  factory NetPrinter.manual(String host, {int port = 631, String path = 'ipp/print'}) =>
      NetPrinter(name: 'طابعة $host', host: host, port: port, resourcePath: path);
}

/// يبحث عن الطابعات المعلنة عبر mDNS/Bonjour (نفس طريقة AirPrint و Mopria).
class PrinterDiscovery {
  static const _channel = MethodChannel('printx/multicast');

  static const _services = {
    '_ipp._tcp.local': 'ipp',
    '_ipps._tcp.local': 'ipps',
    '_pdl-datastream._tcp.local': 'raw',
    '_printer._tcp.local': 'lpd',
  };

  Future<List<NetPrinter>> scan({Duration timeout = const Duration(seconds: 4)}) async {
    final found = <String, NetPrinter>{};
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('acquire');
      } catch (_) {}
    }
    final client = MDnsClient(rawDatagramSocketFactory: (dynamic host, int port,
        {bool reuseAddress = true, bool reusePort = false, int ttl = 1}) {
      return RawDatagramSocket.bind(host, port,
          reuseAddress: true,
          reusePort: !Platform.isWindows && reusePort,
          ttl: ttl);
    });
    try {
      await client.start();
      await Future.wait(_services.entries
          .map((e) => _scanService(client, e.key, e.value, found, timeout)));
    } finally {
      client.stop();
      if (Platform.isAndroid) {
        try {
          await _channel.invokeMethod('release');
        } catch (_) {}
      }
    }

    // إذا نفس الطابعة ظهرت بأكثر من بروتوكول نفضّل IPP.
    final byHost = <String, NetPrinter>{};
    for (final p in found.values) {
      final existing = byHost[p.host];
      if (existing == null || _rank(p) > _rank(existing)) byHost[p.host] = p;
    }
    final list = byHost.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  int _rank(NetPrinter p) => switch (p.protocol) {
        'ipp' => p.secure ? 3 : 4,
        'raw' => 2,
        _ => 1,
      };

  Future<void> _scanService(MDnsClient client, String service, String kind,
      Map<String, NetPrinter> found, Duration timeout) async {
    try {
      await for (final ptr in client.lookup<PtrResourceRecord>(
          ResourceRecordQuery.serverPointer(service),
          timeout: timeout)) {
        final instance = ptr.domainName;
        final txt = <String, String>{};
        try {
          await for (final t in client.lookup<TxtResourceRecord>(
              ResourceRecordQuery.text(instance),
              timeout: const Duration(seconds: 2))) {
            for (final line in t.text.split('\n')) {
              final i = line.indexOf('=');
              if (i > 0) txt[line.substring(0, i)] = line.substring(i + 1);
            }
          }
        } catch (_) {}
        await for (final srv in client.lookup<SrvResourceRecord>(
            ResourceRecordQuery.service(instance),
            timeout: const Duration(seconds: 2))) {
          await for (final ip in client.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target),
              timeout: const Duration(seconds: 2))) {
            final name = instance.replaceAll('.$service', '').replaceAll(r'\032', ' ');
            final p = NetPrinter(
              name: name,
              host: ip.address.address,
              port: srv.port,
              resourcePath: txt['rp'] ?? 'ipp/print',
              secure: kind == 'ipps',
              protocol: kind == 'ipps' ? 'ipp' : kind,
              txt: txt,
            );
            found[p.key] = p;
          }
        }
      }
    } catch (_) {
      // شبكة لا تدعم البث المتعدد أو منفذ مشغول: نتجاهل ونكمل.
    }
  }
}
