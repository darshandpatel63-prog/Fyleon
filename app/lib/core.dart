// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// The link to the Rust core (crate rld-ffi) through dart:ffi (docs/v3/35).
// Commands go in as text lines, events come back as text lines. No secret ever comes through here.
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

class CoreEvent {
  const CoreEvent(this.name, this.fields);

  final String name;
  final Map<String, String> fields;

  String field(String key) => fields[key] ?? '';
}

String unescapeValue(String text) {
  return text.replaceAll('%7C', '|').replaceAll('%0A', '\n').replaceAll('%0D', '\r').replaceAll('%25', '%');
}

/// `name|key=value|key=value`. Returns null for an empty line.
CoreEvent? parseEvent(String line) {
  if (line.isEmpty) return null;
  final parts = line.split('|');
  final fields = <String, String>{};
  for (var i = 1; i < parts.length; i++) {
    final eq = parts[i].indexOf('=');
    if (eq > 0) {
      fields[parts[i].substring(0, eq)] = unescapeValue(parts[i].substring(eq + 1));
    }
  }
  return CoreEvent(parts[0], fields);
}

typedef _VersionN = ffi.Uint32 Function();
typedef _VersionD = int Function();
typedef _AllocN = ffi.Pointer<ffi.Uint8> Function(ffi.Size);
typedef _AllocD = ffi.Pointer<ffi.Uint8> Function(int);
typedef _FreeN = ffi.Void Function(ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _FreeD = void Function(ffi.Pointer<ffi.Uint8>, int);
typedef _StartN = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size, ffi.Uint16);
typedef _StartD = int Function(ffi.Pointer<ffi.Uint8>, int, int);
typedef _BufN = ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size);
typedef _BufD = int Function(ffi.Pointer<ffi.Uint8>, int);
typedef _StopN = ffi.Int32 Function();
typedef _StopD = int Function();

class CoreHost {
  CoreHost._();

  static final CoreHost instance = CoreHost._();

  /// The version of the C interface that this app was written for.
  static const int expectedVersion = 1;
  static const int _pollSize = 65536;

  /// Why the core is not running (shown on the screen), or null.
  String? error;
  bool _started = false;
  late _AllocD _alloc;
  late _FreeD _free;
  late _StartD _start;
  late _BufD _send;
  late _BufD _poll;
  late _BufD _lastError;
  late _StopD _stop;
  ffi.Pointer<ffi.Uint8>? _pollBuf;

  bool get running => _started;

  bool start() {
    if (_started) return true;
    try {
      final lib = ffi.DynamicLibrary.open(Platform.isWindows ? 'rld_ffi.dll' : 'librld_ffi.so');
      final version = lib.lookupFunction<_VersionN, _VersionD>('rld_version')();
      if (version != expectedVersion) {
        error = 'the library has version $version, the app expects $expectedVersion';
        return false;
      }
      _alloc = lib.lookupFunction<_AllocN, _AllocD>('rld_alloc');
      _free = lib.lookupFunction<_FreeN, _FreeD>('rld_free');
      _start = lib.lookupFunction<_StartN, _StartD>('rld_start');
      _send = lib.lookupFunction<_BufN, _BufD>('rld_send');
      _poll = lib.lookupFunction<_BufN, _BufD>('rld_poll');
      _lastError = lib.lookupFunction<_BufN, _BufD>('rld_last_error');
      _stop = lib.lookupFunction<_StopN, _StopD>('rld_stop');
      final code = _withText(_dataDir(), (ptr, len) => _start(ptr, len, 0));
      if (code != 0) {
        error = 'start failed ($code): ${_readLastError()}';
        return false;
      }
      final buf = _alloc(_pollSize);
      if (buf.address == 0) {
        error = 'no memory for the event buffer';
        _stop();
        return false;
      }
      _pollBuf = buf;
      _started = true;
      error = null;
      return true;
    } catch (e) {
      error = '$e';
      return false;
    }
  }

  /// Queues one command. Returns false when it was refused (the reason is in [error]).
  bool send(String command) {
    if (!_started) return false;
    try {
      final code = _withText(command, (ptr, len) => _send(ptr, len));
      if (code != 0) {
        error = 'command refused ($code): ${_readLastError()}';
        return false;
      }
      return true;
    } catch (e) {
      error = '$e';
      return false;
    }
  }

  /// The events that arrived since the last call.
  List<CoreEvent> poll() {
    final buf = _pollBuf;
    if (!_started || buf == null) return const <CoreEvent>[];
    final n = _poll(buf, _pollSize);
    if (n <= 0) return const <CoreEvent>[];
    final text = utf8.decode(buf.asTypedList(n), allowMalformed: true);
    final out = <CoreEvent>[];
    for (final line in text.split('\n')) {
      final event = parseEvent(line);
      if (event != null) out.add(event);
    }
    return out;
  }

  void stop() {
    if (!_started) return;
    _started = false;
    final buf = _pollBuf;
    _pollBuf = null;
    _stop();
    if (buf != null) _free(buf, _pollSize);
  }

  T _withText<T>(String text, T Function(ffi.Pointer<ffi.Uint8>, int) body) {
    final bytes = utf8.encode(text);
    final ptr = _alloc(bytes.length);
    if (ptr.address == 0) throw StateError('no memory');
    try {
      ptr.asTypedList(bytes.length).setAll(0, bytes);
      return body(ptr, bytes.length);
    } finally {
      _free(ptr, bytes.length);
    }
  }

  String _readLastError() {
    final buf = _alloc(1024);
    if (buf.address == 0) return '';
    try {
      final n = _lastError(buf, 1024);
      if (n <= 0) return '';
      return utf8.decode(buf.asTypedList(n), allowMalformed: true);
    } finally {
      _free(buf, 1024);
    }
  }

  /// The app's private folder. (Test build: plain files; the system's secure storage comes later.)
  String _dataDir() {
    if (Platform.isWindows) {
      final base = Platform.environment['APPDATA'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.systemTemp.path;
      return '$base\\RemoteLinkDesk';
    }
    // Android: systemTemp is <app folder>/cache, so its parent is the app's private folder.
    return '${Directory.systemTemp.parent.path}/files/rld';
  }
}
