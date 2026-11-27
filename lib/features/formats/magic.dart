import 'dart:convert';
import 'dart:typed_data';

// Content detection (blueprint section 5.1: "extension is only a hint; magic bytes win"). Pure Dart, tested.
// Give it the first bytes of a file (40 KB is enough for every signature here, ISO needs 32 774).

class MagicResult {
  const MagicResult(this.label, {this.ext, this.isText = false});

  /// Human name of the detected format ("PNG image", "ZIP archive"...).
  final String label;

  /// Typical extension of that format (used for "Open as" and to pick a viewer), null when unknown.
  final String? ext;

  /// true = looks like plain text (UTF-8 / ASCII / UTF-16 with BOM).
  final bool isText;
}

bool _at(Uint8List h, int off, List<int> sig) {
  if (h.length < off + sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (h[off + i] != sig[i]) return false;
  }
  return true;
}

bool _ascii(Uint8List h, int off, String s) => _at(h, off, s.codeUnits);

/// How many bytes [detectMagic] wants to see.
const magicHeadBytes = 40 * 1024;

MagicResult? detectMagic(Uint8List h) {
  if (h.isEmpty) return const MagicResult('Empty file');
  // documents
  if (_ascii(h, 0, '%PDF')) return const MagicResult('PDF document', ext: 'pdf');
  if (_ascii(h, 0, '{\\rtf')) return const MagicResult('Rich Text document', ext: 'rtf', isText: true);
  if (_at(h, 0, [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])) return const MagicResult('Microsoft Office 97-2003 file (DOC / XLS / PPT / MSG)');
  if (_ascii(h, 0, 'AT&TFORM') && _ascii(h, 12, 'DJV')) return const MagicResult('DjVu document', ext: 'djvu');
  // images
  if (_at(h, 0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return const MagicResult('PNG image', ext: 'png');
  if (_at(h, 0, [0xFF, 0xD8, 0xFF])) return const MagicResult('JPEG image', ext: 'jpg');
  if (_ascii(h, 0, 'GIF87a') || _ascii(h, 0, 'GIF89a')) return const MagicResult('GIF image', ext: 'gif');
  if (_ascii(h, 0, 'BM') && h.length > 14 && h[6] == 0 && h[7] == 0) return const MagicResult('BMP image', ext: 'bmp');
  if (_at(h, 0, [0x49, 0x49, 0x2A, 0x00]) || _at(h, 0, [0x4D, 0x4D, 0x00, 0x2A])) return const MagicResult('TIFF image (or camera RAW)', ext: 'tiff');
  if (_ascii(h, 0, '8BPS')) return const MagicResult('Photoshop image', ext: 'psd');
  if (_at(h, 0, [0x00, 0x00, 0x01, 0x00]) && h.length > 5 && h[4] > 0 && h[5] == 0) return const MagicResult('Windows icon', ext: 'ico');
  if (_ascii(h, 0, 'gimp xcf')) return const MagicResult('GIMP image', ext: 'xcf');
  if (_at(h, 0, [0x76, 0x2F, 0x31, 0x01])) return const MagicResult('OpenEXR image', ext: 'exr');
  if (_ascii(h, 0, 'DDS ')) return const MagicResult('DirectDraw texture', ext: 'dds');
  if (_at(h, 0, [0xFF, 0x0A]) || _at(h, 0, [0x00, 0x00, 0x00, 0x0C, 0x4A, 0x58, 0x4C, 0x20])) return const MagicResult('JPEG XL image', ext: 'jxl');
  if (h.length > 2 && h[0] == 0x50 && h[1] >= 0x31 && h[1] <= 0x37 && (h[2] == 0x0A || h[2] == 0x0D || h[2] == 0x20)) {
    return const MagicResult('Netpbm image (PBM / PGM / PPM)', ext: 'pnm');
  }
  // RIFF family
  if (_ascii(h, 0, 'RIFF')) {
    if (_ascii(h, 8, 'WEBP')) return const MagicResult('WebP image', ext: 'webp');
    if (_ascii(h, 8, 'WAVE')) return const MagicResult('WAV audio', ext: 'wav');
    if (_ascii(h, 8, 'AVI ')) return const MagicResult('AVI video', ext: 'avi');
    return const MagicResult('RIFF container');
  }
  // ISO base media (MP4, MOV, HEIC, AVIF, 3GP, M4A)
  if (_ascii(h, 4, 'ftyp') && h.length >= 12) {
    final brand = String.fromCharCodes(h.sublist(8, 12));
    if (brand == 'heic' || brand == 'heix' || brand == 'mif1' || brand == 'msf1' || brand == 'heim' || brand == 'heis') return const MagicResult('HEIC image', ext: 'heic');
    if (brand == 'avif' || brand == 'avis') return const MagicResult('AVIF image', ext: 'avif');
    if (brand.startsWith('M4A') || brand.startsWith('M4B')) return const MagicResult('M4A audio', ext: 'm4a');
    if (brand.startsWith('3g')) return const MagicResult('3GP video', ext: '3gp');
    if (brand == 'qt  ') return const MagicResult('QuickTime video', ext: 'mov');
    if (brand.startsWith('crx')) return const MagicResult('Canon RAW (CR3)', ext: 'cr3');
    return const MagicResult('MP4 video', ext: 'mp4');
  }
  if (_at(h, 0, [0x1A, 0x45, 0xDF, 0xA3])) {
    final probe = latin1.decode(h.sublist(0, h.length < 64 ? h.length : 64), allowInvalid: true);
    return probe.contains('webm') ? const MagicResult('WebM video', ext: 'webm') : const MagicResult('Matroska video (MKV)', ext: 'mkv');
  }
  if (_ascii(h, 0, 'FLV')) return const MagicResult('Flash video', ext: 'flv');
  if (_at(h, 0, [0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11])) return const MagicResult('Windows Media (WMV / WMA)', ext: 'wmv');
  if (_at(h, 0, [0x00, 0x00, 0x01, 0xBA])) return const MagicResult('MPEG video', ext: 'mpg');
  if (h.length > 376 && h[0] == 0x47 && h[188] == 0x47 && h[376] == 0x47) return const MagicResult('MPEG transport stream video', ext: 'ts');
  // audio
  if (_ascii(h, 0, 'ID3')) return const MagicResult('MP3 audio', ext: 'mp3');
  if (h.length > 1 && h[0] == 0xFF && (h[1] & 0xE0) == 0xE0 && (h[1] & 0x06) != 0) return const MagicResult('MP3 / AAC audio', ext: 'mp3');
  if (_ascii(h, 0, 'fLaC')) return const MagicResult('FLAC audio', ext: 'flac');
  if (_ascii(h, 0, 'OggS')) {
    final probe = latin1.decode(h.sublist(0, h.length < 80 ? h.length : 80), allowInvalid: true);
    if (probe.contains('OpusHead')) return const MagicResult('Opus audio', ext: 'opus');
    if (probe.contains('theora')) return const MagicResult('Ogg video', ext: 'ogv');
    return const MagicResult('Ogg audio', ext: 'ogg');
  }
  if (_ascii(h, 0, 'MThd')) return const MagicResult('MIDI music', ext: 'mid');
  if (_ascii(h, 0, '#!AMR')) return const MagicResult('AMR voice audio', ext: 'amr');
  if (_ascii(h, 0, 'FORM') && (_ascii(h, 8, 'AIFF') || _ascii(h, 8, 'AIFC'))) return const MagicResult('AIFF audio', ext: 'aiff');
  if (_ascii(h, 0, 'MAC ')) return const MagicResult('Monkey\'s Audio (APE)', ext: 'ape');
  if (_ascii(h, 0, 'wvpk')) return const MagicResult('WavPack audio', ext: 'wv');
  if (_ascii(h, 0, 'DSD ')) return const MagicResult('DSD audio', ext: 'dsf');
  // archives
  if (_at(h, 0, [0x50, 0x4B, 0x03, 0x04]) || _at(h, 0, [0x50, 0x4B, 0x05, 0x06])) return const MagicResult('ZIP archive (or a ZIP-based file)', ext: 'zip');
  if (_ascii(h, 0, 'Rar!')) return const MagicResult('RAR archive', ext: 'rar');
  if (_at(h, 0, [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])) return const MagicResult('7-Zip archive', ext: '7z');
  if (_at(h, 0, [0x1F, 0x8B])) return const MagicResult('GZIP compressed', ext: 'gz');
  if (_ascii(h, 0, 'BZh')) return const MagicResult('BZIP2 compressed', ext: 'bz2');
  if (_at(h, 0, [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00])) return const MagicResult('XZ compressed', ext: 'xz');
  if (_at(h, 0, [0x28, 0xB5, 0x2F, 0xFD])) return const MagicResult('Zstandard compressed', ext: 'zst');
  if (_at(h, 0, [0x04, 0x22, 0x4D, 0x18])) return const MagicResult('LZ4 compressed', ext: 'lz4');
  if (_ascii(h, 0, 'MSCF')) return const MagicResult('Windows cabinet', ext: 'cab');
  if (_ascii(h, 0, '!<arch>')) return const MagicResult('Unix archive (DEB / .a)', ext: 'deb');
  if (_at(h, 0, [0xED, 0xAB, 0xEE, 0xDB])) return const MagicResult('RPM package', ext: 'rpm');
  if (_ascii(h, 257, 'ustar')) return const MagicResult('TAR archive', ext: 'tar');
  if (_ascii(h, 32769, 'CD001')) return const MagicResult('ISO disc image', ext: 'iso');
  // programs, code
  if (_ascii(h, 0, 'MZ')) return const MagicResult('Windows program / library (EXE / DLL)', ext: 'exe');
  if (_at(h, 0, [0x7F, 0x45, 0x4C, 0x46])) return const MagicResult('Linux / Android program (ELF)', ext: 'so');
  if (_at(h, 0, [0xCF, 0xFA, 0xED, 0xFE]) || _at(h, 0, [0xCE, 0xFA, 0xED, 0xFE]) || (_at(h, 0, [0xCA, 0xFE, 0xBA, 0xBE]) && h.length > 7 && h[7] < 20)) {
    return const MagicResult('macOS / iOS program (Mach-O)', ext: 'dylib');
  }
  if (_at(h, 0, [0xCA, 0xFE, 0xBA, 0xBE])) return const MagicResult('Java class', ext: 'class');
  if (_ascii(h, 0, 'dex\n')) return const MagicResult('Android DEX code', ext: 'dex');
  if (_at(h, 0, [0x00, 0x61, 0x73, 0x6D])) return const MagicResult('WebAssembly module', ext: 'wasm');
  // data, fonts, misc
  if (_ascii(h, 0, 'SQLite format 3')) return const MagicResult('SQLite database', ext: 'sqlite');
  if (_at(h, 0, [0x00, 0x01, 0x00, 0x00, 0x00]) || _ascii(h, 0, 'true')) return const MagicResult('TrueType font', ext: 'ttf');
  if (_ascii(h, 0, 'OTTO')) return const MagicResult('OpenType font', ext: 'otf');
  if (_ascii(h, 0, 'ttcf')) return const MagicResult('Font collection', ext: 'ttc');
  if (_ascii(h, 0, 'wOFF')) return const MagicResult('WOFF web font', ext: 'woff');
  if (_ascii(h, 0, 'wOF2')) return const MagicResult('WOFF2 web font', ext: 'woff2');
  if (_ascii(h, 128, 'DICM')) return const MagicResult('DICOM medical image', ext: 'dcm');
  if (_ascii(h, 0, 'SIMPLE  =')) return const MagicResult('FITS science data', ext: 'fits');
  if (_at(h, 0, [0x89, 0x48, 0x44, 0x46, 0x0D, 0x0A, 0x1A, 0x0A])) return const MagicResult('HDF5 data', ext: 'h5');
  if (_ascii(h, 0, 'GGUF')) return const MagicResult('GGUF AI model', ext: 'gguf');
  if (_at(h, 0, [0x93]) && _ascii(h, 1, 'NUMPY')) return const MagicResult('NumPy array', ext: 'npy');
  if (_at(h, 0, [0x80]) && h.length > 1 && h[1] >= 2 && h[1] <= 5) return const MagicResult('Python pickle (never opened, may run code)', ext: 'pkl');
  if (_ascii(h, 0, 'conectix')) return const MagicResult('Virtual hard disk (VHD)', ext: 'vhd');
  if (_ascii(h, 0, 'vhdxfile')) return const MagicResult('Virtual hard disk (VHDX)', ext: 'vhdx');
  if (_ascii(h, 0, 'KDMV')) return const MagicResult('VMware disk (VMDK)', ext: 'vmdk');
  if (_at(h, 0, [0x51, 0x46, 0x49, 0xFB])) return const MagicResult('QEMU disk (QCOW)', ext: 'qcow2');
  if (_ascii(h, 0, 'hsqs')) return const MagicResult('SquashFS image', ext: 'squashfs');
  if (_ascii(h, 0, 'kdbx') || _at(h, 0, [0x03, 0xD9, 0xA2, 0x9A])) return const MagicResult('KeePass database', ext: 'kdbx');
  if (_ascii(h, 0, 'ITSF')) return const MagicResult('Windows help (CHM)', ext: 'chm');
  if (_ascii(h, 0, 'BOOKMOBI') || _ascii(h, 60, 'BOOKMOBI')) return const MagicResult('Kindle / MOBI ebook', ext: 'mobi');
  if (_ascii(h, 0, 'd8:announce') || _ascii(h, 0, 'd4:info') || _ascii(h, 0, 'd13:announce-list')) return const MagicResult('BitTorrent file', ext: 'torrent');
  if (_at(h, 0, [0x4C, 0x00, 0x00, 0x00, 0x01, 0x14, 0x02, 0x00])) return const MagicResult('Windows shortcut', ext: 'lnk');
  if (_ascii(h, 0, '-----BEGIN ')) return const MagicResult('PEM certificate / key', ext: 'pem', isText: true);
  return _textGuess(h);
}

MagicResult? _textGuess(Uint8List h) {
  if (_at(h, 0, [0xFF, 0xFE]) || _at(h, 0, [0xFE, 0xFF])) return const MagicResult('UTF-16 text', ext: 'txt', isText: true);
  final start = _at(h, 0, [0xEF, 0xBB, 0xBF]) ? 3 : 0;
  final n = h.length < 8192 ? h.length : 8192;
  var odd = 0;
  for (var i = start; i < n; i++) {
    final b = h[i];
    if (b == 0) return null;
    if (b < 9 || (b > 13 && b < 32)) odd++;
  }
  if (n - start <= 0 || odd * 20 >= (n - start)) return null;
  // text: a few well known shapes
  final t = latin1.decode(h.sublist(start, n), allowInvalid: true).trimLeft();
  if (t.startsWith('<?xml') || t.startsWith('<svg')) return MagicResult(t.contains('<svg') ? 'SVG drawing' : 'XML text', ext: t.contains('<svg') ? 'svg' : 'xml', isText: true);
  if (t.toLowerCase().startsWith('<!doctype html') || t.toLowerCase().startsWith('<html')) return const MagicResult('HTML page', ext: 'html', isText: true);
  if (t.startsWith('BEGIN:VCARD')) return const MagicResult('Contacts (vCard)', ext: 'vcf', isText: true);
  if (t.startsWith('BEGIN:VCALENDAR')) return const MagicResult('Calendar (iCalendar)', ext: 'ics', isText: true);
  if (t.startsWith('{') || t.startsWith('[')) return const MagicResult('JSON text', ext: 'json', isText: true);
  if (t.startsWith('#!')) return const MagicResult('Script', ext: 'sh', isText: true);
  if (RegExp(r'^1\r?\n\d\d:\d\d:\d\d,\d\d\d --> ').hasMatch(t)) return const MagicResult('SRT subtitles', ext: 'srt', isText: true);
  if (t.startsWith('WEBVTT')) return const MagicResult('WebVTT subtitles', ext: 'vtt', isText: true);
  return const MagicResult('Plain text', ext: 'txt', isText: true);
}

/// Hex view lines: "00000010  48 65 6C 6C 6F ...  |Hello...|" (16 bytes per line). Pure, tested.
List<String> hexLines(Uint8List bytes, {int baseOffset = 0}) {
  final out = <String>[];
  for (var i = 0; i < bytes.length; i += 16) {
    final end = i + 16 < bytes.length ? i + 16 : bytes.length;
    final hex = StringBuffer();
    final txt = StringBuffer();
    for (var j = i; j < i + 16; j++) {
      if (j < end) {
        final b = bytes[j];
        hex.write(b.toRadixString(16).padLeft(2, '0').toUpperCase());
        txt.writeCharCode(b >= 32 && b < 127 ? b : 0x2E);
      } else {
        hex.write('  ');
      }
      hex.write(j == i + 7 ? '  ' : ' ');
    }
    out.add('${(baseOffset + i).toRadixString(16).padLeft(8, '0').toUpperCase()}  $hex |$txt|');
  }
  return out;
}

/// Printable ASCII runs of at least [minLength] characters (like the Unix `strings` tool). Pure, tested.
List<String> extractStrings(Uint8List bytes, {int minLength = 5, int max = 2000}) {
  final out = <String>[];
  final cur = StringBuffer();
  for (final b in bytes) {
    if (b >= 32 && b < 127) {
      cur.writeCharCode(b);
    } else {
      if (cur.length >= minLength) {
        out.add(cur.toString());
        if (out.length >= max) return out;
      }
      cur.clear();
    }
  }
  if (cur.length >= minLength && out.length < max) out.add(cur.toString());
  return out;
}
