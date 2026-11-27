import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/storage/prefs.dart';
import '../../core/utils/archive_utils.dart';
import '../formats/format_catalog.dart';
import 'ed25519.dart';
import 'pack_models.dart';

/// App build number (pubspec "+N"); packs may ask for a minimum.
const _appBuild = int.fromEnvironment('FYLEON_BUILD', defaultValue: 0);

class PacksState {
  const PacksState({
    this.config = const PacksConfig(),
    this.index,
    this.loading = false,
    this.error,
    this.installed = const {},
    this.progress = const {},
    this.wifiOnly = true,
    this.usedBytes = 0,
  });

  final PacksConfig config;
  final PackIndex? index;
  final bool loading;
  final String? error;
  final Map<String, InstalledPack> installed;

  /// id -> 0..1 while downloading / installing.
  final Map<String, double> progress;
  final bool wifiOnly;
  final int usedBytes;

  PacksState copyWith({
    PacksConfig? config,
    PackIndex? index,
    bool? loading,
    String? error,
    bool clearError = false,
    Map<String, InstalledPack>? installed,
    Map<String, double>? progress,
    bool? wifiOnly,
    int? usedBytes,
  }) =>
      PacksState(
        config: config ?? this.config,
        index: index ?? this.index,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        installed: installed ?? this.installed,
        progress: progress ?? this.progress,
        wifiOnly: wifiOnly ?? this.wifiOnly,
        usedBytes: usedBytes ?? this.usedBytes,
      );
}

class PackCancelled implements Exception {
  const PackCancelled();
}

/// Everything that touches the network or disk for Format Packs. Network only when the user opens the page or taps
/// Download (no background polling). Files: app-private `files/packs/<id>/<version>/`, `files/packs/installed.json`,
/// partial downloads in `cache/packs/downloads/` (resumed with HTTP Range).
class PacksController extends Notifier<PacksState> {
  static const _wifiKey = 'packs_wifi_only_v1';
  final Map<String, bool> _cancel = {};

  @override
  PacksState build() {
    final wifi = ref.read(sharedPrefsProvider).getBool(_wifiKey) ?? true;
    Future.microtask(_start);
    return PacksState(wifiOnly: wifi);
  }

  static Future<Directory> _root() async => Directory(p.join((await getApplicationSupportDirectory()).path, 'packs'));

  static Future<Directory> _downloads() async => Directory(p.join((await getTemporaryDirectory()).path, 'packs', 'downloads'));

  Future<void> _start() async {
    PacksConfig cfg = const PacksConfig();
    try {
      final raw = await rootBundle.loadString('config/packs.json');
      cfg = PacksConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {}
    final installed = await _readInstalled();
    state = state.copyWith(config: cfg, installed: installed, usedBytes: await _usedBytes());
  }

  static Future<Map<String, InstalledPack>> _readInstalled() async {
    try {
      final f = File(p.join((await _root()).path, 'installed.json'));
      if (!f.existsSync()) return {};
      final j = jsonDecode(await f.readAsString());
      final out = <String, InstalledPack>{};
      if (j is List) {
        for (final e in j) {
          final i = InstalledPack.fromJson(e);
          if (i != null) out[i.id] = i;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeInstalled(Map<String, InstalledPack> m) async {
    final root = await _root();
    root.createSync(recursive: true);
    final tmp = File(p.join(root.path, 'installed.json.tmp'));
    await tmp.writeAsString(jsonEncode(m.values.map((e) => e.toJson()).toList()));
    await tmp.rename(p.join(root.path, 'installed.json'));
  }

  static Future<int> _usedBytes() async {
    try {
      final root = await _root();
      if (!root.existsSync()) return 0;
      var n = 0;
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  Future<void> setWifiOnly(bool v) async {
    state = state.copyWith(wifiOnly: v);
    await ref.read(sharedPrefsProvider).setBool(_wifiKey, v);
  }

  static Future<List<int>> _get(String url, {int maxBytes = 2 * 1024 * 1024}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final rq = await c.getUrl(Uri.parse(url));
      final rs = await rq.close();
      if (rs.statusCode != 200) throw HttpException('HTTP ${rs.statusCode}');
      final out = BytesBuilder();
      await for (final chunk in rs) {
        out.add(chunk);
        if (out.length > maxBytes) throw const HttpException('index too big');
      }
      return out.takeBytes();
    } finally {
      c.close(force: true);
    }
  }

  /// Downloads packs_index.json + packs_index.json.sig and checks the signature. Called when the page opens.
  Future<void> refresh() async {
    if (state.config.indexUrl.isEmpty) {
      await _start();
    }
    final cfg = state.config;
    if (!cfg.ready) {
      state = state.copyWith(error: 'Format Packs are not set up yet (no index address / public key in config/packs.json).');
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final body = await _get(cfg.indexUrl);
      final sig = base64.decode(utf8.decode(await _get('${cfg.indexUrl}.sig', maxBytes: 4096)).trim());
      final key = base64.decode(cfg.publicKey);
      final ok = await compute(_verify, (key, body, sig));
      if (!ok) throw const FormatException('The pack list signature is wrong. Nothing was downloaded.');
      final index = PackIndex.parse(body);
      state = state.copyWith(index: index, loading: false);
    } catch (e) {
      state = state.copyWith(loading: false, error: e is FormatException ? e.message : 'Could not load the pack list ($e).');
    }
  }

  static bool _verify((List<int>, List<int>, List<int>) a) => ed25519Verify(a.$1, a.$2, a.$3);

  void cancel(String id) => _cancel[id] = true;

  void _setProgress(String id, double? v) {
    final m = {...state.progress};
    if (v == null) {
      m.remove(id);
    } else {
      m[id] = v;
    }
    state = state.copyWith(progress: m);
  }

  /// Download (resumable) -> sha256 -> unzip + check every file -> atomic move -> installed.json -> register formats.
  /// Throws a readable message on failure; a partial download is kept for "Resume" only after a cancel / network error.
  Future<void> install(PackEntry e) async {
    if (e.disabled) throw const FormatException('This pack was switched off by Fyleon.');
    if (_appBuild > 0 && (state.index?.minAppBuild ?? 0) > _appBuild) throw const FormatException('Please update Fyleon first.');
    _cancel[e.id] = false;
    final dl = await _downloads();
    dl.createSync(recursive: true);
    final part = File(p.join(dl.path, '${e.id}-${e.version}.zip.part'));
    _setProgress(e.id, 0);
    try {
      await _download(e, part);
      _setProgress(e.id, 1);
      final digest = await sha256.bind(part.openRead()).first;
      if (digest.toString() != e.sha256) {
        await part.delete();
        throw const FormatException('The download is damaged (checksum differs). It was deleted, please try again.');
      }
      await compute(_unpack, (part.path, (await _root()).path, e.id, e.version, e.kind.name));
      await part.delete();
      final inst = {...state.installed, e.id: InstalledPack(e.id, e.version, e.sha256, e.sizeBytes, DateTime.now())};
      await _writeInstalled(inst);
      // remove older versions of the same pack
      final dir = Directory(p.join((await _root()).path, e.id));
      for (final v in dir.listSync().whereType<Directory>()) {
        if (p.basename(v.path) != '${e.version}') v.deleteSync(recursive: true);
      }
      state = state.copyWith(installed: inst, usedBytes: await _usedBytes());
      await loadInstalledData();
    } finally {
      _setProgress(e.id, null);
    }
  }

  Future<void> _download(PackEntry e, File part) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var have = part.existsSync() ? part.lengthSync() : 0;
      if (have > e.sizeBytes) {
        part.deleteSync();
        have = 0;
      }
      if (have == e.sizeBytes) return;
      final rq = await c.getUrl(Uri.parse(e.url));
      if (have > 0) rq.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final rs = await rq.close();
      if (rs.statusCode != 200 && rs.statusCode != 206) throw HttpException('HTTP ${rs.statusCode}');
      final append = rs.statusCode == 206 && have > 0;
      if (!append) have = 0; // server ignored the range: start again
      final sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      var got = have;
      try {
        await for (final chunk in rs) {
          if (_cancel[e.id] == true) throw const PackCancelled();
          sink.add(chunk);
          got += chunk.length;
          if (got > e.sizeBytes + 1024) throw const FormatException('The download is bigger than announced.');
          _setProgress(e.id, (got / e.sizeBytes).clamp(0.0, 0.99));
        }
      } finally {
        await sink.close();
      }
    } finally {
      c.close(force: true);
    }
  }

  /// Runs in an isolate. Every name is checked BEFORE anything is written; output goes to a temp folder first.
  static Future<void> _unpack((String, String, String, int, String) a) async {
    final (zipPath, rootPath, id, version, kindName) = a;
    final kind = kindName == 'wasm' ? PackKind.wasm : PackKind.data;
    final z = ZipDecoder().decodeBytes(await File(zipPath).readAsBytes());
    final names = z.files.where((f) => f.isFile).map((f) => f.name).toList();
    final bad = validatePackFiles(kind, names);
    if (bad != null) throw FormatException('Pack refused: $bad');
    final total = z.files.fold<int>(0, (s, f) => s + (f.isFile ? f.size : 0));
    if (total > 300 * 1024 * 1024) throw const FormatException('Pack refused: too big when unpacked.');
    final pj = z.files.firstWhere((f) => f.name == 'pack.json');
    final meta = jsonDecode(utf8.decode(archiveFileBytes(pj)));
    if (meta is! Map || meta['id'] != id) throw const FormatException('Pack refused: pack.json does not match.');
    final tmp = Directory(p.join(rootPath, '.tmp-$id-$version'));
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    tmp.createSync(recursive: true);
    for (final f in z.files.where((f) => f.isFile)) {
      final out = File(p.normalize(p.join(tmp.path, f.name)));
      if (!p.isWithin(tmp.path, out.path)) throw const FormatException('Pack refused: unsafe path.');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(archiveFileBytes(f));
    }
    final dest = Directory(p.join(rootPath, id, '$version'));
    if (dest.existsSync()) dest.deleteSync(recursive: true);
    dest.parent.createSync(recursive: true);
    tmp.renameSync(dest.path);
  }

  Future<void> delete(String id) async {
    final dir = Directory(p.join((await _root()).path, id));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    final inst = {...state.installed}..remove(id);
    await _writeInstalled(inst);
    state = state.copyWith(installed: inst, usedBytes: await _usedBytes());
  }

  Future<void> deleteAll() async {
    for (final id in state.installed.keys.toList()) {
      await delete(id);
    }
  }

  /// Uses what the installed DATA packs contain. Today: "catalog-extra" adds extensions to the format catalog
  /// (only pointing to viewers Fyleon already has). Called at app start and after every install.
  static Future<int> loadInstalledData() async {
    try {
      final inst = await _readInstalled();
      final c = inst['catalog-extra'];
      if (c == null) return 0;
      final f = File(p.join((await _root()).path, 'catalog-extra', '${c.version}', 'data', 'formats.json'));
      if (!f.existsSync()) return 0;
      final j = jsonDecode(await f.readAsString());
      final list = (j is Map ? j['formats'] : j) as List? ?? const [];
      return registerExtraFormats(list.map(FormatInfo.fromPackJson).whereType<FormatInfo>().toList());
    } catch (e) {
      debugPrint('catalog pack: $e');
      return 0;
    }
  }
}

final packsProvider = NotifierProvider<PacksController, PacksState>(PacksController.new);
