import 'dart:io';

import 'package:flutter/material.dart';

import '../files/domain/file_item.dart';
import '../files/domain/file_kind.dart';
import '../viewer/apk_screen.dart';
import '../viewer/archive_viewer.dart';
import '../viewer/epub_viewer.dart';
import '../viewer/image_viewer.dart';
import '../viewer/media_player_screen.dart';
import '../viewer/office_viewer.dart';
import '../viewer/pdf_viewer.dart';
import '../viewer/pptx_viewer.dart';
import '../viewer/text_viewer.dart';
import 'format_catalog.dart';
import 'inspector_screen.dart';
import 'magic.dart';
import 'viewers/doc_viewers.dart';
import 'viewers/geo_viewer.dart';
import 'viewers/mail_viewer.dart';
import 'viewers/misc_viewers.dart';
import 'viewers/model3d_viewer.dart';
import 'viewers/pim_viewers.dart';
import 'viewers/table_viewer.dart';
import 'viewers/tree_viewer.dart';

const _audioExts = {'mp3', 'aac', 'm4a', 'm4b', 'flac', 'wav', 'ogg', 'oga', 'opus', 'amr', 'awb', 'mid', 'midi', 'aif', 'aiff', 'wma', 'mka', '3ga'};

/// Viewers added in session 18 (the old ones keep their place in ViewerScreen).
const newViewers = {
  Viewers.table,
  Viewers.tree,
  Viewers.font,
  Viewers.subtitles,
  Viewers.contacts,
  Viewers.calendar,
  Viewers.mail,
  Viewers.geo,
  Viewers.model3d,
  Viewers.notebook,
  Viewers.odfText,
  Viewers.odfSheet,
  Viewers.odfSlides,
  Viewers.rtf,
  Viewers.fb2,
  Viewers.cert,
  Viewers.comic,
  Viewers.imageDecoded,
  Viewers.inspect,
};

/// Extensions that mean different things: only trust the text viewer when the content really is text.
const _ambiguousText = {'ts', 'vhd', 'nc', 'key', 'sub', 'm', 'v', 's', 'pub', 'lock', 'bak', 'tmp', 'dat', 'hex', 'mk', 'ma'};

bool _isBinaryFile(String path) {
  try {
    final raf = File(path).openSync();
    try {
      final head = raf.readSync(magicHeadBytes);
      return !(detectMagic(head)?.isText ?? false);
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return false;
  }
}

/// The screen for [item] when the format catalog knows better than the old kind switch, else null.
Widget? routeByFormat(FileItem item) {
  final f = formatForName(item.name);
  if (f == null) return null;
  // GeoJSON is JSON, but a track view is what people want
  if (item.ext == 'geojson' || item.ext == 'topojson') return GeoScreen(item: item);
  if (f.viewer == Viewers.text && _ambiguousText.contains(item.ext) && item.size > 0 && _isBinaryFile(item.path)) {
    // e.g. ".ts" MPEG video, ".vhd" disk image, ".key" Keynote: look at the content
    if (item.ext == 'ts') return MediaPlayerScreen(item: item.withKind(FileKind.video));
    return InspectorScreen(item: item);
  }
  if (newViewers.contains(f.viewer)) return viewerById(f.viewer, item);
  // known to the catalog but the old kind list did not know the extension (heic, m4b, flv...): open the right old viewer
  if (item.kind == FileKind.other) return viewerById(f.viewer, item);
  return null;
}

/// Any viewer by id (also used by the Inspector's "Open as").
Widget viewerById(String id, FileItem item) {
  switch (id) {
    case Viewers.pdf:
      return PdfViewerScreen(item: item.withKind(FileKind.pdf));
    case Viewers.epub:
      return EpubViewerScreen(item: item.withKind(FileKind.epub));
    case Viewers.office:
      return OfficeViewerScreen(item: item);
    case Viewers.pptx:
      return PptxViewerScreen(item: item.withKind(FileKind.powerpoint));
    case Viewers.text:
      return TextViewerScreen(item: item.withKind(FileKind.text), forceText: true);
    case Viewers.image:
      return ImageViewerScreen(item: item.withKind(FileKind.image));
    case Viewers.imageDecoded:
      return DecodedImageScreen(item: item);
    case Viewers.archive:
      return ArchiveViewerScreen(item: item.withKind(FileKind.archive));
    case Viewers.apk:
      return ApkScreen(item: item.withKind(FileKind.apk));
    case Viewers.media:
      return MediaPlayerScreen(item: item.withKind(_audioExts.contains(item.ext) ? FileKind.audio : FileKind.video));
    case Viewers.table:
      return CsvViewerScreen(item: item);
    case Viewers.tree:
      return TreeViewerScreen(item: item, xml: !const {'json', 'jsonc', 'json5', 'jsonl', 'ndjson', 'webmanifest', 'har'}.contains(item.ext));
    case Viewers.font:
      return FontScreen(item: item);
    case Viewers.subtitles:
      return const {'srt', 'vtt', 'ass', 'ssa'}.contains(item.ext) ? SubtitleListScreen(item: item) : TextViewerScreen(item: item.withKind(FileKind.text), forceText: true);
    case Viewers.contacts:
      return ContactsScreen(item: item);
    case Viewers.calendar:
      return CalendarScreen(item: item);
    case Viewers.mail:
      return MailScreen(item: item);
    case Viewers.geo:
      return GeoScreen(item: item);
    case Viewers.model3d:
      return Model3dScreen(item: item);
    case Viewers.notebook:
      return NotebookScreen(item: item);
    case Viewers.odfText:
      return DocTextScreen(item: item, kind: 'odt');
    case Viewers.odfSheet:
      return OdsViewerScreen(item: item);
    case Viewers.odfSlides:
      return DocTextScreen(item: item, kind: 'odp');
    case Viewers.rtf:
      return DocTextScreen(item: item, kind: 'rtf');
    case Viewers.fb2:
      return DocTextScreen(item: item, kind: 'fb2');
    case Viewers.cert:
      return CertScreen(item: item);
    case Viewers.comic:
      return ComicScreen(item: item);
    default:
      return InspectorScreen(item: item);
  }
}
