// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import 'package:flutter/widgets.dart';

import 'controller.dart';
import 'home.dart';
import 'splash.dart';
import 'strings.dart';
import 'tokens.dart';

class RldApp extends StatefulWidget {
  const RldApp({super.key});

  @override
  State<RldApp> createState() => _RldAppState();
}

class _RldAppState extends State<RldApp> {
  String _lang = 'en';
  Strings? _strings;
  bool _splashDone = false;
  final DevicesController _controller = DevicesController();

  @override
  void initState() {
    super.initState();
    _load(_lang);
    _controller.start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load(String lang) async {
    final loaded = await Strings.load(lang);
    if (!mounted) return;
    setState(() {
      _lang = lang;
      _strings = loaded;
    });
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'RemoteLinkDesk',
      color: Tokens.navy,
      debugShowCheckedModeBanner: false,
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
        );
      },
      home: DefaultTextStyle(
        style: Tokens.body,
        child: _splashDone
            ? HomePage(strings: _strings, lang: _lang, onLanguage: _load, controller: _controller)
            : SplashScreen(onDone: () => setState(() => _splashDone = true)),
      ),
    );
  }
}
