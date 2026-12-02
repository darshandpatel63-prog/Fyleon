// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// Home screen: language switch, the real list of paired devices, and the "Add a device" panel
// (docs/v3/35). Pairing and a ping between two devices on the same Wi-Fi work; screen sharing,
// files and clipboard are not built yet.
import 'package:flutter/widgets.dart';

import 'controller.dart';
import 'keycap.dart';
import 'strings.dart';
import 'tokens.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.strings,
    required this.lang,
    required this.onLanguage,
    required this.controller,
  });

  final Strings? strings;
  final String lang;
  final void Function(String lang) onLanguage;
  final DevicesController controller;

  String _t(String key, [Map<String, String> args = const {}]) {
    final s = strings;
    return s == null ? key : s.t(key, args);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Container(
          color: Tokens.navy,
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _children(),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _children() {
    final c = controller;
    return [
      Row(
        children: [
          Image.asset('assets/brand/logo-mark.png', width: 46, height: 46),
          const SizedBox(width: 12),
          Expanded(child: Text(_t('app_name'), style: Tokens.title)),
        ],
      ),
      const SizedBox(height: 6),
      Text(_t('onb_welcome_body'), style: Tokens.small),
      const SizedBox(height: 18),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          KeycapButton(label: 'English', compact: true, color: lang == 'en' ? Tokens.cyan : Tokens.navy2, onTap: () => onLanguage('en')),
          KeycapButton(label: '\u0a97\u0ac1\u0a9c\u0ab0\u0abe\u0aa4\u0ac0', compact: true, color: lang == 'gu' ? Tokens.cyan : Tokens.navy2, onTap: () => onLanguage('gu')),
          KeycapButton(label: '\u0939\u093f\u0928\u094d\u0926\u0940', compact: true, color: lang == 'hi' ? Tokens.cyan : Tokens.navy2, onTap: () => onLanguage('hi')),
        ],
      ),
      const SizedBox(height: 22),
      if (c.coreError != null) ...[
        _Panel(
          borderColor: Tokens.red,
          children: [Text(_t('core_missing', {'reason': c.coreError ?? ''}), style: Tokens.body)],
        ),
        const SizedBox(height: 14),
      ],
      if (c.stage != PairStage.none) ..._pairPanel() else ..._deviceList(),
      const SizedBox(height: 26),
      Text(_t('footer_test_build'), style: Tokens.small, textAlign: TextAlign.center),
      const SizedBox(height: 10),
      Text('Powered by D.D. Tech Labs', style: Tokens.small.copyWith(color: Tokens.cyan), textAlign: TextAlign.center),
    ];
  }

  // ---------------------------------------------------------------- the list

  List<Widget> _deviceList() {
    final c = controller;
    return [
      Text(_t('devices_title'), style: Tokens.body.copyWith(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      if (c.peers.isEmpty) Text(_t('devices_none'), style: Tokens.small),
      for (final peer in c.peers) _peerTile(peer),
      if (c.linkMessage != null) ...[
        const SizedBox(height: 4),
        Text(_t('link_failed', {'reason': c.linkMessage ?? ''}), style: Tokens.small.copyWith(color: Tokens.amber)),
      ],
      const SizedBox(height: 18),
      KeycapButton(label: _t('btn_add_device'), color: Tokens.blue, onTap: c.coreError == null ? c.openMenu : null),
    ];
  }

  Widget _peerTile(Peer peer) {
    final c = controller;
    final live = peer.live;
    final name = peer.name.isEmpty ? _t('devices_title') : peer.name;
    final showPing = live && c.pongPeer == peer.id && c.pongMs >= 0;
    return _Panel(
      children: [
        Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: live ? Tokens.green : Tokens.amber, shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: Tokens.body.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(_t('safety_label', {'n': peer.safety}), style: Tokens.small),
                ],
              ),
            ),
            Flexible(
              child: Text(
                live ? _t('state_connected') : _t('state_paired_idle'),
                textAlign: TextAlign.right,
                style: Tokens.small.copyWith(color: live ? Tokens.green : Tokens.amber, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (showPing) ...[
          const SizedBox(height: 8),
          Text(_t('ping_result', {'ms': '${c.pongMs}'}), style: Tokens.small.copyWith(color: Tokens.cyan)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (live) KeycapButton(label: _t('btn_ping'), compact: true, color: Tokens.blue, onTap: c.ping),
            if (live) KeycapButton(label: _t('btn_disconnect'), compact: true, color: Tokens.red, onTap: c.disconnect),
            if (!live) KeycapButton(label: _t('btn_connect'), compact: true, color: Tokens.blue, onTap: () => c.connect(peer.id)),
            KeycapButton(label: _t('btn_forget'), compact: true, color: Tokens.navy2, onTap: () => c.forget(peer.id)),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- the pairing panel

  List<Widget> _pairPanel() {
    final c = controller;
    switch (c.stage) {
      case PairStage.menu:
        return [
          _title('pair_title'),
          const SizedBox(height: 8),
          Text(_t('pair_choose_body'), style: Tokens.small),
          const SizedBox(height: 16),
          KeycapButton(label: _t('pair_host_btn'), color: Tokens.blue, onTap: c.hostStart),
          const SizedBox(height: 14),
          KeycapButton(label: _t('pair_join_btn'), color: Tokens.blue, onTap: c.joinFromClipboard),
          if (c.pasteEmpty) ...[
            const SizedBox(height: 10),
            Text(_t('pair_clipboard_empty'), style: Tokens.small.copyWith(color: Tokens.amber)),
          ],
          const SizedBox(height: 14),
          KeycapButton(label: _t('btn_cancel'), color: Tokens.navy2, onTap: c.closePanel),
        ];
      case PairStage.hostWaiting:
        return [
          _title('pair_title'),
          const SizedBox(height: 8),
          Text(_t('pair_host_wait'), style: Tokens.small),
          if (c.inviteText.isNotEmpty) ...[
            const SizedBox(height: 14),
            _Panel(children: [Text(c.inviteText, style: Tokens.small.copyWith(color: Tokens.white))]),
            const SizedBox(height: 4),
            Text(_t('pair_host_help'), style: Tokens.small),
            const SizedBox(height: 16),
            KeycapButton(label: c.copied ? _t('pair_copied') : _t('pair_copy'), color: Tokens.blue, onTap: c.copyInvite),
          ],
          const SizedBox(height: 14),
          KeycapButton(label: _t('btn_cancel'), color: Tokens.navy2, onTap: c.closePanel),
        ];
      case PairStage.joinConnecting:
        return [
          _title('pair_title'),
          const SizedBox(height: 8),
          Text(_t('pair_connecting'), style: Tokens.small),
          if (c.peerSafety.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_t('safety_label', {'n': c.peerSafety}), style: Tokens.small),
          ],
          const SizedBox(height: 16),
          KeycapButton(label: _t('btn_cancel'), color: Tokens.navy2, onTap: c.closePanel),
        ];
      case PairStage.code:
        return [
          _title('pair_code_title'),
          const SizedBox(height: 12),
          Text(
            _spaced(c.code),
            textAlign: TextAlign.center,
            style: Tokens.title.copyWith(color: Tokens.cyan, fontSize: 44, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Text(_t('pair_code_help'), style: Tokens.small),
          const SizedBox(height: 16),
          KeycapButton(label: _t('pair_same'), color: Tokens.green, onTap: () => c.confirm(true)),
          const SizedBox(height: 14),
          KeycapButton(label: _t('pair_different'), color: Tokens.red, onTap: () => c.confirm(false)),
        ];
      case PairStage.done:
        return [
          _title('pair_done_title'),
          const SizedBox(height: 8),
          Text(_t('pair_done_body', {'name': c.doneName}), style: Tokens.small),
          const SizedBox(height: 16),
          KeycapButton(label: _t('btn_ok'), color: Tokens.blue, onTap: c.closePanel),
        ];
      case PairStage.failed:
        return [
          _title('pair_failed_title'),
          const SizedBox(height: 8),
          Text(c.failReason, style: Tokens.small.copyWith(color: Tokens.amber)),
          const SizedBox(height: 16),
          KeycapButton(label: _t('btn_ok'), color: Tokens.blue, onTap: c.closePanel),
        ];
      case PairStage.none:
        return const <Widget>[];
    }
  }

  Widget _title(String key) {
    return Text(_t(key), style: Tokens.body.copyWith(fontSize: 20, fontWeight: FontWeight.w700));
  }

  /// "123456" becomes "123 456", easier to compare on two screens.
  String _spaced(String digits) {
    if (digits.length != 6) return digits;
    return '${digits.substring(0, 3)} ${digits.substring(3)}';
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children, this.borderColor = const Color(0x3329D3FF)});

  final List<Widget> children;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF16275C), Color(0xFF0E1A42)],
        ),
        border: Border.all(color: borderColor),
        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}
