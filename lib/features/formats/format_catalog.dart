// Format catalog (FORMATS_BLUEPRINT.md section 5.1, built into the app). Pure Dart: no Flutter, easy to test.
// Every extension of the blueprint is listed with its category, what Fyleon can do with it NOW (level) and which
// screen opens it. Session 18 = first real version (F0). "tested" stays false until the owner device-tests a format.

/// Read levels of the blueprint (section 1).
enum ReadLevel {
  /// R1: identify + inspect (type, size, hashes, hex, strings) + open with another app.
  inspect,

  /// R2: rendered view (pages, table, tree, picture, track, 3D...).
  view,

  /// R3: view + edit.
  edit,
}

extension ReadLevelX on ReadLevel {
  String get label => switch (this) {
        ReadLevel.inspect => 'Inspect',
        ReadLevel.view => 'View',
        ReadLevel.edit => 'View + edit',
      };

  String get code => switch (this) {
        ReadLevel.inspect => 'R1',
        ReadLevel.view => 'R2',
        ReadLevel.edit => 'R3',
      };
}

/// Format families (blueprint section 7, A-Z).
enum FormatCategory {
  images('Images'),
  documents('Documents'),
  pdf('PDF & publishing'),
  sheets('Spreadsheets'),
  slides('Presentations'),
  ebooks('eBooks & comics'),
  data('Text & data'),
  code('Code'),
  audio('Audio'),
  video('Video'),
  archives('Archives'),
  cad3d('3D & CAD'),
  fonts('Fonts'),
  databases('Databases'),
  gis('GPS & maps'),
  science('Science'),
  ai('AI / ML'),
  games('Games'),
  system('Apps & system'),
  disks('Disk images'),
  email('Email & contacts'),
  security('Certificates & keys'),
  web('Web'),
  subtitles('Subtitles'),
  animation('Animation'),
  misc('Other');

  const FormatCategory(this.label);

  final String label;
}

/// Which screen opens a format. 'inspect' = the Inspector (always available as a fallback).
abstract final class Viewers {
  static const pdf = 'pdf';
  static const epub = 'epub';
  static const office = 'office'; // DOCX / XLSX (existing)
  static const pptx = 'pptx';
  static const text = 'text'; // text + code viewer / editor (existing)
  static const image = 'image'; // phone decoders (existing)
  static const imageDecoded = 'image_decoded'; // decoded in Dart (TIFF, TGA, PSD, PNM, EXR...)
  static const archive = 'archive';
  static const apk = 'apk';
  static const media = 'media'; // audio / video player (existing)
  static const table = 'table'; // CSV / TSV
  static const tree = 'tree'; // JSON / XML
  static const font = 'font';
  static const subtitles = 'subtitles';
  static const contacts = 'contacts'; // VCF
  static const calendar = 'calendar'; // ICS
  static const mail = 'mail'; // EML / MBOX
  static const geo = 'geo'; // GPX / KML / GeoJSON
  static const model3d = 'model3d'; // STL / OBJ
  static const notebook = 'notebook'; // Jupyter
  static const odfText = 'odf_text'; // ODT / FODT
  static const odfSheet = 'odf_sheet'; // ODS
  static const odfSlides = 'odf_slides'; // ODP (text of every slide)
  static const rtf = 'rtf';
  static const fb2 = 'fb2';
  static const cert = 'cert';
  static const comic = 'comic'; // CBZ / CBT
  static const inspect = 'inspect';
}

class FormatInfo {
  const FormatInfo(this.name, this.category, this.extensions, this.level, this.viewer, {this.note = '', this.pack});

  final String name;
  final FormatCategory category;
  final List<String> extensions;
  final ReadLevel level;
  final String viewer;

  /// Honest limit shown to the user ("first sheet only", "device dependent"...).
  final String note;

  /// Format Pack that will add a real viewer later (blueprint section 7). null = none planned.
  final String? pack;

  /// From a downloaded data pack ("catalog-extra"): data only, the viewer must be one Fyleon already has.
  static FormatInfo? fromPackJson(Object? j) {
    if (j is! Map) return null;
    final cat = FormatCategory.values.where((c) => c.name == j['category']).firstOrNull ?? FormatCategory.misc;
    final level = ReadLevel.values.where((l) => l.name == j['level']).firstOrNull ?? ReadLevel.inspect;
    final viewer = '${j['viewer'] ?? Viewers.inspect}';
    if (!knownViewers.contains(viewer)) return null;
    final exts = j['extensions'] is List ? (j['extensions'] as List).map((e) => '$e'.toLowerCase().replaceFirst('.', '')).where((e) => RegExp(r'^[a-z0-9_+-]{1,20}$').hasMatch(e)).toList() : <String>[];
    if (exts.isEmpty) return null;
    return FormatInfo('${j['name'] ?? 'Format'}', cat, exts, level, viewer, note: '${j['note'] ?? 'Added by the catalog pack'}');
  }
}

/// Every viewer id the app has (a data pack can only point to these).
const knownViewers = {
  Viewers.pdf, Viewers.epub, Viewers.office, Viewers.pptx, Viewers.text, Viewers.image, Viewers.imageDecoded, Viewers.archive, Viewers.apk,
  Viewers.media, Viewers.table, Viewers.tree, Viewers.font, Viewers.subtitles, Viewers.contacts, Viewers.calendar, Viewers.mail, Viewers.geo,
  Viewers.model3d, Viewers.notebook, Viewers.odfText, Viewers.odfSheet, Viewers.odfSlides, Viewers.rtf, Viewers.fb2, Viewers.cert, Viewers.comic,
  Viewers.inspect,
};

final List<FormatInfo> _extra = [];

/// Formats added by the downloaded catalog pack. A pack entry may only ADD an unknown extension or UPGRADE one that
/// the app can only inspect; it never replaces a real built-in viewer.
int registerExtraFormats(List<FormatInfo> extra) {
  var n = 0;
  for (final f in extra) {
    for (final e in f.extensions) {
      final cur = _byExt[e];
      if (cur == null || (cur.level == ReadLevel.inspect && f.level != ReadLevel.inspect)) {
        _byExt[e] = f;
        n++;
      }
    }
    _extra.add(f);
  }
  return n;
}

/// Built-in catalog + catalog-pack entries (for the Supported formats and Format Packs pages).
List<FormatInfo> get allFormats => [...formatCatalog, ..._extra];

const _v = ReadLevel.view;
const _e = ReadLevel.edit;
const _i = ReadLevel.inspect;
const _c = FormatCategory.images;

/// The catalog. Order inside a category = how the Supported formats screen lists it.
const formatCatalog = <FormatInfo>[
  // ---------------------------------------------------------------- A. images
  FormatInfo('Everyday images', _c, ['jpg', 'jpeg', 'jfif', 'png', 'gif', 'webp', 'bmp', 'wbmp', 'ico'], _e, Viewers.image, note: 'Photo editor for JPG / PNG'),
  FormatInfo('HEIC / HEIF / AVIF', _c, ['heic', 'heif', 'heics', 'avif'], _v, Viewers.image, note: 'Uses the phone decoder (Android 9+ for HEIC, 12+ for AVIF)'),
  FormatInfo('Pro images', _c, ['tif', 'tiff', 'tga', 'psd', 'pnm', 'pbm', 'pgm', 'ppm', 'pam', 'exr', 'cur', 'dds', 'pvr'], _v, Viewers.imageDecoded,
      note: 'Decoded inside Fyleon. PSD: merged picture only, no layers'),
  FormatInfo('SVG drawings', _c, ['svg', 'svgz'], _e, Viewers.text, note: 'Preview through "Open as preview" / Preview button'),
  FormatInfo('Camera RAW', _c, ['dng', 'cr2', 'cr3', 'nef', 'arw', 'orf', 'rw2', 'raf', 'srw', 'pef'], _i, Viewers.inspect, note: 'Planned: embedded preview (pack img-raw)', pack: 'img-raw'),
  FormatInfo('Design files', _c, ['xcf', 'kra', 'ora', 'pdn', 'cdr', 'eps', 'ps', 'emf', 'wmf', 'jxl', 'jp2', 'j2k', 'hdr', 'ktx', 'ktx2'], _i, Viewers.inspect,
      note: 'Planned: design-preview / img-pro packs', pack: 'img-pro'),

  // ---------------------------------------------------------------- B. documents
  FormatInfo('Word (OOXML)', FormatCategory.documents, ['docx', 'docm', 'dotx', 'dotm'], _v, Viewers.office, note: 'Text and tables; macros never run'),
  FormatInfo('OpenDocument text', FormatCategory.documents, ['odt', 'ott', 'fodt'], _v, Viewers.odfText, note: 'Headings, paragraphs, lists, tables'),
  FormatInfo('Rich text', FormatCategory.documents, ['rtf'], _v, Viewers.rtf, note: 'Text with paragraphs; pictures not shown'),
  FormatInfo('Plain text & markup', FormatCategory.documents, ['txt', 'text', 'md', 'markdown', 'rst', 'adoc', 'asciidoc', 'org', 'tex', 'latex', 'bib', 'typ', 'nfo', 'log', 'diff', 'patch'], _e,
      Viewers.text),
  FormatInfo('Legacy Word & others', FormatCategory.documents, ['doc', 'wps', 'wpd', 'hwp', 'hwpx', 'abw', 'pages', 'sxw', 'lwp'], _i, Viewers.inspect,
      note: 'Planned: doc-legacy pack. "Try as text" may show the words', pack: 'doc-legacy'),

  // ---------------------------------------------------------------- C. PDF & publishing
  FormatInfo('PDF', FormatCategory.pdf, ['pdf', 'ai'], _v, Viewers.pdf),
  FormatInfo('Publishing (XML)', FormatCategory.pdf, ['idml', 'sla', 'slaz'], _i, Viewers.inspect),
  FormatInfo('XPS / DjVu / publisher', FormatCategory.pdf, ['xps', 'oxps', 'djvu', 'djv', 'indd', 'qxd', 'qxp', 'pmd', 'mif'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- D. sheets
  FormatInfo('Excel (OOXML)', FormatCategory.sheets, ['xlsx', 'xlsm', 'xltx'], _v, Viewers.office),
  FormatInfo('CSV / TSV tables', FormatCategory.sheets, ['csv', 'tsv', 'tab', 'psv'], _v, Viewers.table, note: 'Sort, search, sticky header; 200 000 rows max'),
  FormatInfo('OpenDocument sheet', FormatCategory.sheets, ['ods', 'ots', 'fods'], _v, Viewers.odfSheet, note: 'All sheets, values (no formulas shown)'),
  FormatInfo('Legacy spreadsheets', FormatCategory.sheets, ['xls', 'xlsb', 'numbers', 'wk1', 'wks', '123', 'qpw', 'gnumeric', 'sxc', 'et'], _i, Viewers.inspect,
      note: 'Planned: sheet-legacy pack', pack: 'sheet-legacy'),

  // ---------------------------------------------------------------- E. slides
  FormatInfo('PowerPoint (OOXML)', FormatCategory.slides, ['pptx', 'ppsx', 'potx', 'pptm'], _v, Viewers.pptx),
  FormatInfo('OpenDocument slides', FormatCategory.slides, ['odp', 'otp', 'fodp'], _v, Viewers.odfSlides, note: 'Text of every slide (no drawing yet)'),
  FormatInfo('Legacy slides', FormatCategory.slides, ['ppt', 'pps', 'pot', 'key', 'sxi', 'dps'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- F. ebooks
  FormatInfo('EPUB', FormatCategory.ebooks, ['epub'], _v, Viewers.epub),
  FormatInfo('FictionBook', FormatCategory.ebooks, ['fb2'], _v, Viewers.fb2, note: 'Chapters, text, cover'),
  FormatInfo('Comics', FormatCategory.ebooks, ['cbz', 'cbt'], _v, Viewers.comic, note: 'Page by page, zoom'),
  FormatInfo('Kindle & others', FormatCategory.ebooks, ['mobi', 'azw', 'azw3', 'kfx', 'prc', 'cbr', 'cb7', 'ibooks', 'lit'], _i, Viewers.inspect,
      note: 'Planned: ebook-extra pack. DRM files are never unlocked', pack: 'ebook-extra'),

  // ---------------------------------------------------------------- G. text & data
  FormatInfo('JSON family', FormatCategory.data, ['json', 'jsonc', 'json5', 'jsonl', 'ndjson', 'geojson', 'webmanifest', 'har', 'topojson'], _e, Viewers.tree,
      note: 'Tree view + text; GeoJSON also as a track'),
  FormatInfo('XML family', FormatCategory.data, ['xml', 'xsd', 'xsl', 'xslt', 'rss', 'atom', 'opml', 'plist', 'resx', 'xaml', 'rdf', 'gml'], _e, Viewers.tree),
  FormatInfo('Config & text data', FormatCategory.data, ['yaml', 'yml', 'toml', 'ini', 'cfg', 'conf', 'properties', 'env', 'editorconfig', 'sql', 'graphql', 'gql', 'proto', 'ttl', 'nt'], _e,
      Viewers.text),
  FormatInfo('Binary data', FormatCategory.data, ['msgpack', 'cbor', 'bson', 'parquet', 'avro', 'orc', 'pb', 'npy', 'npz', 'mat', 'rds', 'sav', 'dta'], _i, Viewers.inspect,
      note: 'Planned: data-binary / sci-core packs', pack: 'data-binary'),

  // ---------------------------------------------------------------- H. code
  FormatInfo('Source code', FormatCategory.code, [
    'dart', 'java', 'kt', 'kts', 'js', 'mjs', 'cjs', 'ts', 'jsx', 'tsx', 'css', 'scss', 'sass', 'less', 'py', 'pyw', 'c', 'h', 'cpp', 'cc', 'cxx', 'hpp', 'hh', 'cs', 'go', 'rs',
    'rb', 'php', 'swift', 'm', 'mm', 'sh', 'bash', 'zsh', 'fish', 'bat', 'cmd', 'ps1', 'psm1', 'gradle', 'groovy', 'lua', 'r', 'vue', 'svelte', 'pl', 'pm', 'scala', 'tf', 'hcl',
    'smali', 'asm', 's', 'vb', 'vbs', 'fs', 'fsx', 'clj', 'cljs', 'ex', 'exs', 'erl', 'hs', 'elm', 'ml', 'nim', 'zig', 'v', 'sv', 'vhd', 'vhdl', 'sol', 'f90', 'f', 'for', 'cob',
    'cbl', 'pas', 'jl', 'cmake', 'mk', 'nix', 'bicep', 'dockerfile',
  ], _e, Viewers.text, note: 'Syntax colours for the common languages'),
  FormatInfo('Jupyter notebooks', FormatCategory.code, ['ipynb'], _v, Viewers.notebook, note: 'Cells and saved outputs; nothing is executed'),
  FormatInfo('Compiled code', FormatCategory.code, ['class', 'pyc', 'wasm', 'dex', 'o', 'lib', 'a'], _i, Viewers.inspect, note: 'Header only; never executed'),

  // ---------------------------------------------------------------- I. audio
  FormatInfo('Audio', FormatCategory.audio, ['mp3', 'aac', 'm4a', 'm4b', 'flac', 'wav', 'ogg', 'oga', 'opus', 'amr', 'awb', 'mid', 'midi', 'aif', 'aiff', 'wma', 'mka', '3ga'], _v, Viewers.media,
      note: 'Plays with the phone decoders; some (WMA...) depend on the phone'),
  FormatInfo('Audio (needs a decoder pack)', FormatCategory.audio, ['ape', 'wv', 'dsf', 'dff', 'ac3', 'eac3', 'dts', 'mod', 'xm', 's3m', 'it', 'au', 'caf', 'ra'], _i, Viewers.inspect),
  FormatInfo('Playlists & lyrics', FormatCategory.audio, ['m3u', 'm3u8', 'pls', 'xspf', 'cue', 'lrc'], _e, Viewers.text),

  // ---------------------------------------------------------------- J. video
  FormatInfo('Video', FormatCategory.video, ['mp4', 'm4v', 'mov', 'mkv', 'webm', '3gp', '3g2', 'ts', 'mts', 'm2ts', 'mpg', 'mpeg', 'avi', 'flv', 'wmv', 'ogv', 'vob', 'asf'], _v, Viewers.media,
      note: 'Quality engine + HW/SW decoders; codec support depends on the phone'),
  FormatInfo('Pro video', FormatCategory.video, ['mxf', 'r3d', 'braw', 'rm', 'rmvb', 'dv'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- K. archives
  FormatInfo('ZIP family', FormatCategory.archives, ['zip', 'jar', 'war', 'ear', 'aar', 'aab', 'apks', 'xapk', 'apkm', 'ipa', 'crx', 'xpi', 'vsix', 'nupkg', 'whl', 'egg', 'mcpack', 'mcworld', 'obb'], _v,
      Viewers.archive, note: 'Browse folders, open any file inside, extract'),
  FormatInfo('TAR / GZ / BZ2 / XZ', FormatCategory.archives, ['tar', 'gz', 'tgz', 'bz2', 'tbz2', 'xz', 'txz', 'ova', 'unitypackage'], _v, Viewers.archive),
  FormatInfo('7z / RAR / others', FormatCategory.archives, ['7z', 'rar', 'zst', 'lz4', 'lzma', 'cab', 'iso', 'cpio', 'rpm', 'deb', 'dmg', 'arj', 'zipx', 'wim'], _i, Viewers.inspect,
      note: 'Planned: archive-plus pack', pack: 'archive-plus'),

  // ---------------------------------------------------------------- L. 3D & CAD
  FormatInfo('3D models', FormatCategory.cad3d, ['stl', 'obj'], _v, Viewers.model3d, note: 'Turn, zoom, wireframe / solid'),
  FormatInfo('CAD & G-code (text)', FormatCategory.cad3d, ['gcode', 'nc', 'scad', 'dxf', 'kicad_pcb', 'kicad_sch', 'ma'], _e, Viewers.text, note: 'Source text; drawing view planned (cad-view pack)'),
  FormatInfo('Other 3D / CAD', FormatCategory.cad3d, ['gltf', 'glb', 'ply', '3mf', 'fbx', 'dae', '3ds', 'usd', 'usdz', 'step', 'stp', 'iges', 'igs', 'dwg', 'blend', 'skp', 'f3d', 'rvt'], _i,
      Viewers.inspect, pack: 'cad-view'),

  // ---------------------------------------------------------------- M. fonts
  FormatInfo('Fonts', FormatCategory.fonts, ['ttf', 'otf'], _v, Viewers.font, note: 'Name, style, version, sample text in any size'),
  FormatInfo('Web & old fonts', FormatCategory.fonts, ['ttc', 'otc', 'woff', 'woff2', 'eot', 'pfa', 'pfb', 'bdf', 'pcf', 'fon', 'fnt'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- N. databases
  FormatInfo('Databases', FormatCategory.databases, ['sqlite', 'sqlite3', 'db', 'db3', 'mdb', 'accdb', 'dbf', 'realm', 'ldb', 'rdb', 'duckdb'], _i, Viewers.inspect,
      note: 'Planned: SQLite browser (read-only first)', pack: 'db-view'),

  // ---------------------------------------------------------------- O. GIS
  FormatInfo('GPS tracks & places', FormatCategory.gis, ['gpx', 'kml', 'tcx'], _v, Viewers.geo, note: 'Track drawing, distance, points; no map tiles yet'),
  FormatInfo('Map files', FormatCategory.gis, ['kmz', 'shp', 'shx', 'gpkg', 'mbtiles', 'fit', 'las', 'laz', 'pbf', 'osm', 'nc'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- P. science
  FormatInfo('Science text', FormatCategory.science, ['fasta', 'fa', 'fastq', 'fq', 'gb', 'gbk', 'pdb', 'cif', 'mmcif', 'sdf', 'mol', 'mol2', 'cml', 'xyz'], _e, Viewers.text),
  FormatInfo('Science binary & medical', FormatCategory.science, ['fits', 'h5', 'hdf5', 'he5', 'dcm', 'dicom', 'nii', 'nrrd', 'mnc', 'pkl', 'pickle'], _i, Viewers.inspect,
      note: 'Pickle files are never unpickled. Medical files: not for diagnosis'),

  // ---------------------------------------------------------------- Q. AI / ML
  FormatInfo('AI models', FormatCategory.ai, ['safetensors', 'gguf', 'onnx', 'tflite', 'pt', 'pth', 'ckpt', 'keras', 'mlmodel'], _i, Viewers.inspect,
      note: 'Header info (Safetensors / GGUF tensor list); never executed'),

  // ---------------------------------------------------------------- R. games
  FormatInfo('Game text files', FormatCategory.games, ['tscn', 'tres', 'gd', 'godot', 'uproject', 'mcmeta'], _e, Viewers.text),
  FormatInfo('Game data', FormatCategory.games, ['wad', 'pak', 'vpk', 'uasset', 'umap', 'sav', 'rom', 'nes', 'gba', 'wem', 'bnk'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- S. system
  FormatInfo('Android apps', FormatCategory.system, ['apk'], _v, Viewers.apk, note: 'Install, Play Protect, unpack, SHA-256'),
  FormatInfo('Programs & libraries', FormatCategory.system, ['exe', 'dll', 'sys', 'msi', 'msix', 'appx', 'so', 'elf', 'dylib', 'bin', 'img', 'efi', 'ko'], _i, Viewers.inspect,
      note: 'Header (Windows / Linux / Mac) + hashes; never executed'),
  FormatInfo('System text', FormatCategory.system, ['reg', 'hex', 'desktop', 'service', 'url', 'webloc', 'gitignore', 'gitattributes', 'npmrc'], _e, Viewers.text),

  // ---------------------------------------------------------------- T. disk images
  FormatInfo('Disk & VM images', FormatCategory.disks, ['vhd', 'vhdx', 'vmdk', 'vdi', 'qcow', 'qcow2', 'raw', 'squashfs'], _i, Viewers.inspect),
  FormatInfo('VM descriptions', FormatCategory.disks, ['ovf', 'vbox', 'vmx'], _e, Viewers.tree),

  // ---------------------------------------------------------------- U. email & contacts
  FormatInfo('Email', FormatCategory.email, ['eml', 'mbox', 'mht', 'mhtml'], _v, Viewers.mail, note: 'Headers, text / HTML body, attachments (save / open); remote pictures blocked'),
  FormatInfo('Contacts', FormatCategory.email, ['vcf', 'vcard'], _v, Viewers.contacts, note: 'All cards: names, numbers, mails, addresses, photo'),
  FormatInfo('Calendar', FormatCategory.email, ['ics', 'ical', 'ifb'], _v, Viewers.calendar, note: 'Events by date'),
  FormatInfo('Outlook mail', FormatCategory.email, ['msg', 'pst', 'ost'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- V. security
  FormatInfo('Certificates', FormatCategory.security, ['pem', 'crt', 'cer', 'der', 'csr'], _v, Viewers.cert, note: 'Subject, issuer, validity, fingerprints; keys are not shown'),
  FormatInfo('Keys & encrypted', FormatCategory.security, ['key', 'p12', 'pfx', 'p7b', 'p7c', 'jks', 'keystore', 'gpg', 'pgp', 'asc', 'kdbx', 'enc'], _i, Viewers.inspect,
      note: 'Identified only; passwords are never asked'),
  FormatInfo('SSH', FormatCategory.security, ['pub', 'known_hosts'], _e, Viewers.text),

  // ---------------------------------------------------------------- W. web
  FormatInfo('Web pages', FormatCategory.web, ['html', 'htm', 'xhtml'], _e, Viewers.text, note: 'Code + live preview'),
  FormatInfo('Web archives', FormatCategory.web, ['warc', 'wbn'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- X. subtitles
  FormatInfo('Subtitles', FormatCategory.subtitles, ['srt', 'vtt', 'ass', 'ssa', 'sub', 'sbv', 'smi', 'ttml', 'dfxp'], _v, Viewers.subtitles,
      note: 'SRT / VTT / ASS shown as a timed list; others as text'),

  // ---------------------------------------------------------------- Y. animation
  FormatInfo('Animations', FormatCategory.animation, ['apng', 'lottie'], _v, Viewers.image),
  FormatInfo('Animation projects', FormatCategory.animation, ['riv', 'aep', 'fla', 'xfl', 'spine'], _i, Viewers.inspect),

  // ---------------------------------------------------------------- Z. misc
  FormatInfo('Checksums & misc text', FormatCategory.misc, ['md5', 'sha1', 'sha256', 'sha512', 'sfv', 'bak', 'tmp', 'lock'], _e, Viewers.text),
  FormatInfo('Torrent', FormatCategory.misc, ['torrent'], _i, Viewers.inspect, note: 'Name, files and tracker shown in the Inspector'),
];

final Map<String, FormatInfo> _byExt = () {
  final m = <String, FormatInfo>{};
  for (final f in formatCatalog) {
    for (final e in f.extensions) {
      m.putIfAbsent(e, () => f); // first entry wins
    }
  }
  return m;
}();

/// Names that ARE the format (no extension): Dockerfile, Makefile, LICENSE...
const _nameOnly = <String, String>{
  'dockerfile': 'dockerfile',
  'makefile': 'mk',
  'gnumakefile': 'mk',
  'cmakelists.txt': 'cmake',
  'license': 'txt',
  'licence': 'txt',
  'readme': 'md',
  'changelog': 'md',
  'authors': 'txt',
  'copying': 'txt',
  'known_hosts': 'known_hosts',
  '.gitignore': 'gitignore',
  '.gitattributes': 'gitattributes',
  '.editorconfig': 'editorconfig',
  '.env': 'env',
  '.npmrc': 'npmrc',
  'gemfile': 'rb',
  'podfile': 'rb',
  'vagrantfile': 'rb',
  'jenkinsfile': 'groovy',
  'procfile': 'txt',
};

String _extOf(String name) {
  final n = name.toLowerCase();
  final dot = n.lastIndexOf('.');
  if (dot <= 0 || dot == n.length - 1) return '';
  return n.substring(dot + 1);
}

/// Catalog entry for a file name (extension first, then the special names). null = not in the catalog.
FormatInfo? formatForName(String fileName) {
  final lower = fileName.toLowerCase();
  final byName = _nameOnly[lower];
  if (byName != null) return _byExt[byName];
  if (lower.endsWith('.tar.gz') || lower.endsWith('.tar.bz2') || lower.endsWith('.tar.xz')) return _byExt['tar'];
  return _byExt[_extOf(lower)];
}

FormatInfo? formatForExt(String ext) => _byExt[ext.toLowerCase().replaceFirst('.', '')];

/// Every catalog extension (for counters and the search).
int get catalogExtensionCount => _byExt.length;

/// Search used by Settings > Supported formats: name, category, extension with or without dot.
List<FormatInfo> searchFormats(String query, {FormatCategory? category}) {
  final q = query.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
  return allFormats.where((f) {
    if (category != null && f.category != category) return false;
    if (q.isEmpty) return true;
    return f.name.toLowerCase().contains(q) || f.category.label.toLowerCase().contains(q) || f.extensions.any((e) => e == q || e.startsWith(q));
  }).toList();
}
