import 'package:flutter/material.dart';

import '../files/domain/file_item.dart';
import '../formats/inspector_screen.dart';

/// Kept for old call sites: since session 18 every "unsupported" file opens the Inspector
/// (real type, facts, hex, hashes, "Open as", "Open with another app").
class UnsupportedViewerScreen extends StatelessWidget {
  const UnsupportedViewerScreen({super.key, required this.item, this.reason});

  final FileItem item;
  final String? reason;

  @override
  Widget build(BuildContext context) => InspectorScreen(item: item, reason: reason);
}
