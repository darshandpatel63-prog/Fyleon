// Session 19: Format Packs (Ed25519 check, pack list, file rules, catalog pack) + the RTF test fix of session 18.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/formats/format_catalog.dart';
import 'package:fyleon/features/packs/ed25519.dart';
import 'package:fyleon/features/packs/pack_models.dart';

List<int> _hex(String h) => [for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];

// a real list made by tool/build_packs.py and signed with a throw-away key (Python "cryptography")
const _pub = 'RioAMU0kEwaroN0/ktOZvCEexgRwqNgSPqGwNKXknSg=';
const _body = 'ewogImluZGV4VmVyc2lvbiI6IDEsCiAibWluQXBwQnVpbGQiOiAwLAogInBhY2tzIjogWwogIHsKICAgImlkIjogImNhdGFsb2ctZXh0cmEiLAogICAibmFtZSI6ICJNb3JlIGZpbGUgdHlwZXMgKGNhdGFsb2cpIiwKICAgImNhdGVnb3J5IjogIm1pc2MiLAogICAia2luZCI6ICJEIiwKICAgInZlcnNpb24iOiAxLAogICAic2l6ZUJ5dGVzIjogMTUzNCwKICAgInNoYTI1NiI6ICJhMDlkZjMzNmIyY2ZmNjIxMWY1MjAyNDM0NWZlNGFmMmRlNGNjZDYxMWE1NWY0NWZkMzk5YWNmMzUxOTg2NDc4IiwKICAgInVybCI6ICJodHRwczovL2V4YW1wbGUudGVzdC94L2NhdGFsb2ctZXh0cmEtMS56aXAiLAogICAiZm9ybWF0cyI6IFsKICAgICJnbHRmIiwKICAgICJqc29ubGQiLAogICAgImF2c2MiLAogICAgIm1keCIsCiAgICAiYXN0cm8iLAogICAgInBsYW50dW1sIiwKICAgICJwdW1sIiwKICAgICJtbWQiLAogICAgImRvdCIsCiAgICAiZ3YiLAogICAgImh0dHAiLAogICAgInNsbiIsCiAgICAiY3Nwcm9qIiwKICAgICJiemwiLAogICAgImppbmphIiwKICAgICJoYnMiLAogICAgInR3aWciLAogICAgInB1ZyIKICAgXSwKICAgInRhZ3MiOiBbCiAgICAiY2F0YWxvZyIsCiAgICAidGV4dCIsCiAgICAiY29uZmlnIiwKICAgICJ0ZW1wbGF0ZXMiLAogICAgImRpYWdyYW1zIgogICBdLAogICAiZGVzY3JpcHRpb24iOiAiVGVhY2hlcyBGeWxlb24gYWJvdXQgZXh0cmEgdGV4dCwgY29uZmlnLCB0ZW1wbGF0ZSBhbmQgZGlhZ3JhbS1zb3VyY2UgZmlsZSB0eXBlcyBzbyB0aGV5IG9wZW4gaW4gdGhlIHRleHQgZWRpdG9yIG9yIHRoZSBKU09OIHRyZWUgaW5zdGVhZCBvZiB0aGUgSW5zcGVjdG9yLiBEYXRhIG9ubHk6IG5vIGNvZGUuIiwKICAgImxpY2Vuc2UiOiAiU2FtZSBsaWNlbmNlIGFzIEZ5bGVvbiAob3duZXIncyBvd24gZGF0YSkiCiAgfQogXQp9';
const _sig = 'dRdcHyRJv2d0aXPKyoVBg1yN7Ci5qnIXuve7sY8+TE8LtLhjMTy6Pkg7PYliyUWeFUoxLlpdjfzXK5wcx8huDw==';

void main() {
  group('ed25519 (RFC 8032 test vectors)', () {
    final pub1 = _hex('d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a');
    final sig1 = _hex('e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b');
    final pub2 = _hex('3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c');
    final sig2 = _hex('92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00');
    test('valid signatures', () {
      expect(ed25519Verify(pub1, const [], sig1), isTrue);
      expect(ed25519Verify(pub2, const [0x72], sig2), isTrue);
    });
    test('wrong message, key or signature', () {
      expect(ed25519Verify(pub1, const [1], sig1), isFalse);
      expect(ed25519Verify(pub2, const [], sig1), isFalse);
      final bad = [...sig2]..[10] ^= 1;
      expect(ed25519Verify(pub2, const [0x72], bad), isFalse);
      expect(ed25519Verify(pub2, const [0x72], sig2.sublist(0, 63)), isFalse);
    });
    test('a pack list signed by tool/build_packs.py', () {
      final body = base64.decode(_body);
      expect(ed25519Verify(base64.decode(_pub), body, base64.decode(_sig)), isTrue);
      final changed = [...body]..[20] ^= 1;
      expect(ed25519Verify(base64.decode(_pub), changed, base64.decode(_sig)), isFalse);
      final index = PackIndex.parse(body);
      expect(index.packs.single.id, 'catalog-extra');
      expect(index.packs.single.kind, PackKind.data);
      expect(index.packs.single.formats, contains('gltf'));
    });
  });

  group('pack list', () {
    Map<String, Object> ok() => {
          'id': 'cad-view',
          'name': 'CAD',
          'category': 'cad3d',
          'kind': 'W',
          'version': 3,
          'sizeBytes': 1000,
          'sha256': 'a' * 64,
          'url': 'https://example.com/cad-view-3.zip',
          'formats': ['DXF', 'gcode'],
        };
    test('valid entry', () {
      final e = PackEntry.tryParse(ok())!;
      expect(e.kind, PackKind.wasm);
      expect(e.formats, ['dxf', 'gcode']);
    });
    test('unsafe entries are dropped', () {
      expect(PackEntry.tryParse({...ok(), 'kind': 'N'}), isNull); // native code: never
      expect(PackEntry.tryParse({...ok(), 'url': 'http://example.com/x.zip'}), isNull);
      expect(PackEntry.tryParse({...ok(), 'id': '../evil'}), isNull);
      expect(PackEntry.tryParse({...ok(), 'sha256': 'xyz'}), isNull);
      expect(PackEntry.tryParse({...ok(), 'sizeBytes': 0}), isNull);
      expect(PackIndex.parse(utf8.encode(jsonEncode({'packs': [ok(), {...ok(), 'kind': 'N'}]}))).packs.length, 1);
    });
    test('status', () {
      final e = PackEntry.tryParse(ok())!;
      expect(packStatus(e, null), PackStatus.available);
      expect(packStatus(e, InstalledPack('cad-view', 3, '', 1, DateTime(2026))), PackStatus.installed);
      expect(packStatus(e, InstalledPack('cad-view', 2, '', 1, DateTime(2026))), PackStatus.update);
      expect(packStatus(PackEntry.tryParse({...ok(), 'disabled': true})!, null), PackStatus.disabled);
      final back = InstalledPack.fromJson(InstalledPack('x', 2, 'abc', 5, DateTime(2026, 11, 27)).toJson())!;
      expect(back.version, 2);
      expect(back.installedAt, DateTime(2026, 11, 27));
    });
  });

  group('files inside a pack', () {
    test('data pack', () {
      expect(validatePackFiles(PackKind.data, ['pack.json', 'LICENSE', 'data/formats.json']), isNull);
      expect(validatePackFiles(PackKind.data, ['data/x.json']), 'pack.json missing');
      expect(validatePackFiles(PackKind.data, ['pack.json', 'lib/arm64/libx.so']), contains('code files'));
      expect(validatePackFiles(PackKind.data, ['pack.json', 'classes.dex']), contains('code files'));
      expect(validatePackFiles(PackKind.data, ['pack.json', 'm.wasm']), contains('cannot contain a module'));
      expect(validatePackFiles(PackKind.data, ['pack.json', '../../evil.json']), contains('unsafe path'));
      expect(validatePackFiles(PackKind.data, ['pack.json', '/abs.json']), contains('unsafe path'));
      expect(validatePackFiles(PackKind.data, ['pack.json', 'a.html']), contains('not allowed'));
    });
    test('module pack', () {
      expect(validatePackFiles(PackKind.wasm, ['pack.json', 'module.wasm', 'data/t.bin']), isNull);
    });
    test('size text', () {
      expect(packSize(3400000), '3.2 MB');
      expect(packSize(2048), '2 KB');
    });
  });

  group('catalog pack', () {
    test('only known viewers, only add or upgrade', () {
      expect(FormatInfo.fromPackJson({'name': 'x', 'extensions': ['abc'], 'viewer': 'run_code'}), isNull);
      final extra = [
        FormatInfo.fromPackJson({'name': 'Z', 'category': 'code', 'extensions': ['zzqq', '.ZZQ2'], 'level': 'edit', 'viewer': 'text'})!,
        FormatInfo.fromPackJson({'name': 'CSV again', 'category': 'data', 'extensions': ['csv'], 'level': 'edit', 'viewer': 'text'})!,
        FormatInfo.fromPackJson({'name': 'glTF', 'category': 'cad3d', 'extensions': ['gltf'], 'level': 'view', 'viewer': 'tree'})!,
      ];
      expect(extra.first.extensions, ['zzqq', 'zzq2']);
      registerExtraFormats(extra);
      expect(formatForName('a.zzqq')?.viewer, Viewers.text);
      expect(formatForName('a.csv')?.viewer, Viewers.table); // a real built-in viewer is never replaced
      expect(formatForName('scene.gltf')?.viewer, Viewers.tree); // inspect-only was upgraded
      expect(searchFormats('zzq').map((f) => f.name), contains('Z'));
    });
    test('planned packs are named in the catalog', () {
      expect(formatForName('house.dwg')?.pack, 'cad-view');
      expect(formatForName('photo.cr2')?.pack, 'img-raw');
    });
  });

  test('config', () {
    expect(const PacksConfig().ready, isFalse);
    expect(PacksConfig.fromJson({'indexUrl': 'https://x/y.json', 'publicKey': 'abc'}).ready, isTrue);
    expect(PacksConfig.fromJson({'indexUrl': 'http://x/y.json', 'publicKey': 'abc'}).ready, isFalse);
  });
}
