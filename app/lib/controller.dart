// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
// What the screens show about devices and pairing. It turns the events of the Rust core into state.
import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';

import 'core.dart';

class Peer {
  const Peer({
    required this.id,
    required this.name,
    required this.safety,
    required this.state,
    required this.live,
    required this.addr,
  });

  final String id;
  final String name;
  final String safety;
  final String state;
  final bool live;
  final String addr;
}

enum PairStage { none, menu, hostWaiting, joinConnecting, code, done, failed }

class DevicesController extends ChangeNotifier {
  DevicesController({CoreHost? host}) : _host = host ?? CoreHost.instance;

  final CoreHost _host;
  Timer? _timer;

  /// Why the core could not start (null when it runs).
  String? coreError;
  List<Peer> peers = const <Peer>[];
  List<Peer> _building = <Peer>[];

  PairStage stage = PairStage.none;
  String inviteText = '';
  String code = '';
  String peerSafety = '';
  String doneName = '';
  String failReason = '';
  bool copied = false;
  bool pasteEmpty = false;

  /// The last problem with a link (connect failed, link lost); shown under the list.
  String? linkMessage;
  String? pongPeer;
  int pongMs = -1;

  void start() {
    if (!_host.start()) {
      coreError = _host.error ?? 'unknown error';
      notifyListeners();
      return;
    }
    coreError = null;
    _host.send('list');
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
  }

  void _tick() {
    final events = _host.poll();
    if (events.isEmpty) return;
    for (final event in events) {
      _apply(event);
    }
    notifyListeners();
  }

  void _apply(CoreEvent e) {
    switch (e.name) {
      case 'invite':
        inviteText = e.field('text');
        copied = false;
        stage = PairStage.hostWaiting;
        break;
      case 'joining':
        peerSafety = e.field('safety');
        stage = PairStage.joinConnecting;
        break;
      case 'sas':
        code = e.field('code');
        stage = PairStage.code;
        break;
      case 'paired':
        doneName = e.field('name');
        stage = PairStage.done;
        break;
      case 'pair_failed':
        failReason = e.field('reason');
        stage = PairStage.failed;
        break;
      case 'peer':
        _building.add(Peer(
          id: e.field('id'),
          name: e.field('name'),
          safety: e.field('safety'),
          state: e.field('state'),
          live: e.field('live') == '1',
          addr: e.field('addr'),
        ));
        break;
      case 'peers_end':
        peers = _building;
        _building = <Peer>[];
        break;
      case 'link_up':
        linkMessage = null;
        pongMs = -1;
        _host.send('list');
        break;
      case 'link_down':
        {
          pongMs = -1;
          final reason = e.field('reason');
          // our own "disconnect" is not a problem; anything else is shown
          linkMessage = reason == 'you disconnected' ? null : reason;
          _host.send('list');
          break;
        }
      case 'link_failed':
      case 'link_refused':
      case 'connect_failed':
        linkMessage = e.field('reason');
        break;
      case 'pong':
        pongPeer = e.field('peer');
        pongMs = int.tryParse(e.field('ms')) ?? -1;
        break;
      case 'error':
        linkMessage = e.field('text');
        break;
      default:
        break;
    }
  }

  // ---- what the buttons do

  void openMenu() {
    stage = PairStage.menu;
    pasteEmpty = false;
    notifyListeners();
  }

  void hostStart() {
    inviteText = '';
    stage = PairStage.hostWaiting;
    _host.send('host_start');
    notifyListeners();
  }

  Future<void> joinFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').replaceAll(RegExp(r'[\r\n\t]+'), '').trim();
    if (text.isEmpty) {
      pasteEmpty = true;
      notifyListeners();
      return;
    }
    pasteEmpty = false;
    stage = PairStage.joinConnecting;
    _host.send('join|$text');
    notifyListeners();
  }

  Future<void> copyInvite() async {
    await Clipboard.setData(ClipboardData(text: inviteText));
    copied = true;
    notifyListeners();
  }

  void confirm(bool same) {
    _host.send(same ? 'confirm|1' : 'confirm|0');
  }

  /// Leaves the pairing panel. A pairing that is still running is cancelled.
  void closePanel() {
    if (stage == PairStage.hostWaiting || stage == PairStage.joinConnecting || stage == PairStage.code) {
      _host.send('cancel');
    }
    stage = PairStage.none;
    _host.send('list');
    notifyListeners();
  }

  void connect(String id) {
    linkMessage = null;
    _host.send('connect|$id');
    notifyListeners();
  }

  void ping() {
    pongMs = -1;
    _host.send('ping');
  }

  void disconnect() {
    _host.send('disconnect');
  }

  void forget(String id) {
    _host.send('forget|$id');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _host.stop();
    super.dispose();
  }
}
