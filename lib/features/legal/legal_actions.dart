import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/native/native_bridge.dart';

/// Opens a page of the Fyleon website in the phone's browser. If no browser can be started, the address is copied instead.
Future<void> openLegalUrl(BuildContext context, String url) async {
  final ok = await NativeBridge.instance.openUrl(url);
  if (ok || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: url));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No browser found. The link was copied.')));
}
