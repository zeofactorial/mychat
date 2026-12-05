import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'i18n.dart';
import 'main.dart';
import 'popup_banner.dart' show navKey;
import 'widgets.dart';

/// ICE সার্ভার। শুধু STUN দিয়ে মোবাইল ডেটা/ভিন্ন নেটওয়ার্কে কল কানেক্ট হয় না, তাই TURN লাগে।
/// TURN এর তথ্য config.dart এ বসাও।
List<Map<String, dynamic>> get kIceServers => [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      if (turnUsername.isNotEmpty) ...[
        {'urls': 'turn:$turnHost:80', 'username': turnUsername, 'credential': turnCredential},
        {'urls': 'turn:$turnHost:80?transport=tcp', 'username': turnUsername, 'credential': turnCredential},
        {'urls': 'turn:$turnHost:443', 'username': turnUsername, 'credential': turnCredential},
        {'urls': 'turns:$turnHost:443?transport=tcp', 'username': turnUsername, 'credential': turnCredential},
      ],
    ];

Widget m_text(String s) => m.Text(s);

String netLabel(String n) {
  switch (n) {
    case 'slow':
      return 'Slow network';
    case 'weak':
      return 'Weak connection';
    case 'reconnecting':
      return 'Reconnecting...';
    default:
      return '';
  }
}

String _fmt(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

/// নোটিফিকেশনের Accept চেপে অ্যাপ খুললে, এই কলটা নিজে থেকে রিসিভ হবে
String? pendingAcceptCallId;

class CallService {
  CallService._();
  static final CallService I = CallService._();

  RealtimeChannel? _my;
  CallSession? current;
  final Set<String> _finished = {}; // শেষ হওয়া কল: পুরোনো invite আবার রিং করবে না
  final Map<String, List<Map<String, dynamic>>> _early = {}; // ইনভাইটের আগে আসা ICE

  /// লগইনের পর একবার চালাও: call_signals টেবিলে নিজের নামে আসা সিগন্যাল শোনে
  void start() {
    if (_my != null) return;
    _my = supabase
        .channel('call-sig-$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'call_signals',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'to_user', value: myId),
          callback: (p) => _onRow(p.newRecord),
        )
        .subscribe((status, err) {
      if (status == RealtimeSubscribeStatus.subscribed) _catchUp();
      if (status == RealtimeSubscribeStatus.channelError || status == RealtimeSubscribeStatus.timedOut) {
        Future.delayed(const Duration(seconds: 3), refresh);
      }
    });
  }

  /// নোটিফিকেশনের "Accept" চাপলে: কল পেজ খোলার পর নিজে থেকেই রিসিভ হবে
  void acceptFromNotification(String? id) {
    if (id == null || id.isEmpty) return;
    final s = current;
    if (s != null && s.callId == id) {
      // কল পেজ আগেই খোলা আছে: সরাসরি রিসিভ
      Future.delayed(const Duration(milliseconds: 250), () {
        if (current == s && s.state.value == 'incoming') s.accept();
      });
      return;
    }
    // ইনভাইট এখনো প্রসেস হয়নি: আসামাত্র রিসিভ হবে, আর হারানো ইনভাইট খুঁজে আনি
    pendingAcceptCallId = id;
    Future.delayed(const Duration(seconds: 60), () {
      if (pendingAcceptCallId == id) pendingAcceptCallId = null;
    });
    _catchUp();
  }

  /// অ্যাপ ফিরে এলে আবার সাবস্ক্রাইব
  void refresh() {
    if (_my == null) return;
    final old = _my!;
    _my = null;
    supabase.removeChannel(old).whenComplete(start);
  }

  void stop() {
    if (_my != null) supabase.removeChannel(_my!);
    _my = null;
  }

  /// অ্যাপ বন্ধ/অফলাইন থাকলে যে কল এসেছিল (শেষ ৪৫ সেকেন্ড) সেটা এখন রিং করাও
  Future<void> _catchUp() async {
    try {
      final since = DateTime.now().toUtc().subtract(const Duration(seconds: 60)).toIso8601String();
      final rows = await supabase
          .from('call_signals')
          .select()
          .eq('to_user', myId)
          .gt('created_at', since)
          .order('created_at', ascending: true);
      final ended = <String>{
        for (final r in rows)
          if (r['kind'] == 'cancel' || r['kind'] == 'end') r['call_id'] as String
      };
      final seenInvite = <String>{};
      for (final r in rows) {
        final id = r['call_id'] as String;
        final kind = r['kind'];
        if (_finished.contains(id) && current?.callId != id) continue;
        final ts = DateTime.tryParse('${r['created_at']}');
        if (kind == 'invite' && ts != null && DateTime.now().toUtc().difference(ts.toUtc()).inSeconds > 40) continue;
        final isEnd = kind == 'cancel' || kind == 'end' || kind == 'reject' || kind == 'busy';
        final m = Map<String, dynamic>.from(r);
        if (isEnd) {
          if (current?.callId == id) _onRow(m);
          continue;
        }
        if (ended.contains(id) && current?.callId != id) continue;
        if (kind == 'invite' && !seenInvite.add(id)) continue;
        // invite + আগে আসা ICE/answer সবই রিপ্লে (আগে শুধু invite হতো, ICE হারিয়ে যেত)
        _onRow(m);
      }
    } catch (_) {}
  }

  /// সিগন্যাল পাঠানো। সফল হলে null, ব্যর্থ হলে এররের লেখা
  Future<String?> send(String to, Map<String, dynamic> data) async {
    try {
      await supabase.from('call_signals').insert({
        'call_id': data['callId'],
        'from_user': myId,
        'to_user': to,
        'kind': data['type'],
        'payload': data,
      });
      return null;
    } catch (e) {
      return '$e';
    }
  }

  void cleanup(String callId) {
    Future.delayed(const Duration(seconds: 8), () {
      supabase.from('call_signals').delete().eq('call_id', callId).then((_) {}, onError: (_) {});
    });
  }

  void _onRow(Map<String, dynamic> r) {
    final pl = r['payload'];
    final d = <String, dynamic>{if (pl is Map) ...Map<String, dynamic>.from(pl), 'type': r['kind'], 'callId': r['call_id'], 'from': r['from_user']};
    final type = d['type'];
    final id = d['callId'];
    if (id == null) return;
    if (type == 'invite' && _finished.contains(id)) return;
    if (type == 'invite') {
      if (current?.callId == id) {
        if (current!.state.value == 'incoming') send(d['from'] as String, {'type': 'ringing', 'callId': id});
        return;
      }
      if (current != null) {
        send(d['from'] as String, {'type': 'busy', 'callId': id});
        return;
      }
      final s = CallSession(
        callId: id as String,
        peerId: d['from'] as String,
        peerName: (d['name'] as String?) ?? nameOf(d['from'] as String?),
        video: d['video'] == true,
        isCaller: false,
      )..offer = {'sdp': d['sdp'], 'sdpType': d['sdpType']};
      current = s;
      s.startEndWatch();
      send(s.peerId, {'type': 'ringing', 'callId': id});
      s.startRing();
      navKey.currentState?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => CallPage(session: s)));
      for (final e in _early.remove(id) ?? const <Map<String, dynamic>>[]) {
        s.handle(e);
      }
      if (pendingAcceptCallId == id) {
        pendingAcceptCallId = null;
        Future.delayed(const Duration(milliseconds: 400), () {
          if (current == s && s.state.value == 'incoming') s.accept();
        });
      }
      return;
    }
    final s = current;
    if (s == null || s.callId != id) {
      if (type == 'ice') _early.putIfAbsent(id as String, () => []).add(d);
      return;
    }
    s.handle(d);
  }

  Future<void> startCall({required String peerId, required String peerName, required bool video, String? convId}) async {
    if (current != null) return;
    final s = CallSession(
        callId: '${DateTime.now().microsecondsSinceEpoch}',
        peerId: peerId,
        peerName: peerName,
        video: video,
        isCaller: true,
        convId: convId);
    current = s;
    s.startEndWatch();
    navKey.currentState?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => CallPage(session: s)));
    s.startOutgoing();
  }

  void _clear(CallSession s) {
    _finished.add(s.callId);
    if (_finished.length > 50) _finished.remove(_finished.first);
    if (current == s) current = null;
    hideBar();
  }

  // ব্যাক চাপলে কল কাটে না; ওপরে সবুজ বার থাকে, ট্যাপ করলে কলে ফেরা যায়
  OverlayEntry? _bar;

  void minimize(CallSession s, BuildContext ctx) {
    Navigator.of(ctx).pop();
    final overlay = navKey.currentState?.overlay;
    if (overlay == null) return;
    hideBar();
    final e = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Material(
          color: const Color(0xFF1B8A5A),
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: () {
                hideBar();
                navKey.currentState
                    ?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => CallPage(session: s)));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: ValueListenableBuilder<int>(
                  valueListenable: s.seconds,
                  builder: (_, sec, __) => m.Text(
                      '📞 ${s.peerName} · ${sec > 0 ? _fmt(sec) : '...'}${s.net.value == 'ok' ? '' : ' · ${netLabel(s.net.value)}'} — ${t('ট্যাপ করে কলে ফিরো', 'Tap to return to call')}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _bar = e;
    overlay.insert(e);
  }

  void hideBar() {
    _bar?.remove();
    _bar = null;
  }
}

class CallSession {
  final String callId, peerId, peerName;
  final bool video, isCaller;
  final String? convId;
  Map<String, dynamic>? offer;

  late final ValueNotifier<String> state = ValueNotifier(isCaller ? 'calling' : 'incoming');
  final remote = ValueNotifier<MediaStream?>(null);
  final local = ValueNotifier<MediaStream?>(null);
  final muted = ValueNotifier<bool>(false);
  final camOff = ValueNotifier<bool>(false);
  final speaker = ValueNotifier<bool>(false);
  final seconds = ValueNotifier<int>(0);
  final sharing = ValueNotifier<bool>(false);
  final peerSharing = ValueNotifier<bool>(false);
  MediaStream? _screen;
  MediaStreamTrack? _camTrack;

  RTCPeerConnection? _pc;
  bool _remoteSet = false, _inviteSent = false, _closed = false;
  DateTime? _connectedAt;
  final List<RTCIceCandidate> _pendingIce = [];
  final List<Map<String, dynamic>> _outIce = [];
  Timer? _tick, _ring, _timeout, _resend, _conn, _stats, _lost, _slowT;
  String? err;
  Map<String, dynamic>? _inviteMsg;
  // নেটওয়ার্ক অবস্থা: ok | slow | weak | reconnecting
  final net = ValueNotifier<String>('ok');
  bool noAnswer = false;
  int _lastRecv = -1, _lastLost = 0, _stall = 0, _bad = 0;

  CallSession(
      {required this.callId,
      required this.peerId,
      required this.peerName,
      required this.video,
      required this.isCaller,
      this.convId});

  Future<void> _addIce(RTCIceCandidate c) async {
    try {
      await _pc?.addCandidate(c);
    } catch (_) {}
  }

  void _startConnTimer() {
    _conn?.cancel();
    _conn = Timer(const Duration(seconds: 30), _iceFailed);
    _slowT?.cancel();
    _slowT = Timer(const Duration(seconds: 8), () {
      if (!_closed && _connectedAt == null && state.value == 'connecting') net.value = 'slow';
    });
  }

  /// কানেক্ট না হলে চিরকাল "Connecting" না দেখিয়ে কারণসহ কল বন্ধ করো
  void _iceFailed() {
    if (_closed || _connectedAt != null) return;
    err = t('কানেক্ট করা যায়নি। নেটওয়ার্ক বদলে দেখো (TURN সার্ভার লাগতে পারে)', 'Could not connect. Try another network (TURN server may be needed)');
    _send({'type': isCaller ? 'cancel' : 'reject'});
    _finish('failed');
  }

  Future<String?> _send(Map<String, dynamic> d) => CallService.I.send(peerId, {...d, 'callId': callId});

  // ---------- রিং ----------
  void startRing() {
    _ring?.cancel();
    _playTone(true);
    void once() {
      HapticFeedback.vibrate();
    }

    once();
    _ring = Timer.periodic(const Duration(milliseconds: 1800), (_) => once());
    _timeout = Timer(const Duration(seconds: 40), () {
      if (state.value == 'incoming') end();
    });
  }

  void _stopRing() {
    _ring?.cancel();
    _timeout?.cancel();
    _stopTone();
  }

  // ইনকামিং রিংটোন (incoming=true) / কলার যে রিংব্যাক টোন শোনে (false)
  ap.AudioPlayer? _tone;

  Future<void> _playTone(bool incoming) async {
    try {
      _stopTone();
      final p = ap.AudioPlayer();
      _tone = p;
      await p.setReleaseMode(ap.ReleaseMode.loop);
      await p.setAudioContext(ap.AudioContext(
        android: ap.AudioContextAndroid(
          usageType: incoming ? ap.AndroidUsageType.notificationRingtone : ap.AndroidUsageType.voiceCommunication,
          contentType: incoming ? ap.AndroidContentType.sonification : ap.AndroidContentType.speech,
          audioFocus: ap.AndroidAudioFocus.none,
        ),
      ));
      if (_closed || _tone != p) {
        await p.dispose();
        return;
      }
      await p.play(ap.AssetSource(incoming ? 'ringtone.wav' : 'ringback.wav'));
    } catch (_) {}
  }

  void _stopTone() {
    final p = _tone;
    _tone = null;
    if (p == null) return;
    p.stop().then((_) => p.dispose(), onError: (_) {});
  }

  // ---------- মিডিয়া + PeerConnection ----------
  Future<void> _media() async {
    final s = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
              'frameRate': {'ideal': 24}
            }
          : false,
    });
    local.value = s;
    speaker.value = video;
    try {
      await Helper.setSpeakerphoneOn(video);
    } catch (_) {}
  }

  Future<void> _makePc() async {
    final pc = await createPeerConnection({'iceServers': kIceServers, 'sdpSemantics': 'unified-plan', 'iceCandidatePoolSize': 2});
    _pc = pc;
    for (final t in local.value!.getTracks()) {
      await pc.addTrack(t, local.value!);
    }
    pc.onIceCandidate = (c) {
      if (c.candidate == null) return;
      final msg = {'type': 'ice', 'cand': c.candidate, 'mid': c.sdpMid, 'idx': c.sdpMLineIndex};
      if (isCaller && !_inviteSent) {
        _outIce.add(msg);
      } else {
        _send(msg);
      }
    };
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) remote.value = e.streams[0];
    };
    pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _onConnected();
        _recovered();
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _connectedAt != null ? _dropped() : _iceFailed();
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _dropped();
      }
    };
    // কিছু ডিভাইসে onConnectionState ঠিকমতো আসে না, তাই ICE স্টেটও দেখো
    pc.onIceConnectionState = (s) {
      if (s == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          s == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _onConnected();
        _recovered();
      } else if (s == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        _connectedAt != null ? _dropped() : _iceFailed();
      } else if (s == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        _dropped();
      }
    };
  }

  Future<void> startOutgoing() async {
    try {
      await _media();
      await _makePc();
      final o = await _pc!.createOffer({'offerToReceiveAudio': 1, 'offerToReceiveVideo': video ? 1 : 0});
      await _pc!.setLocalDescription(o);
      _inviteMsg = {'type': 'invite', 'name': myName, 'video': video, 'sdp': o.sdp, 'sdpType': o.type};
      // কলের পুশ এখন call-push ওয়েবহুক পাঠায়, তাই এখানে আলাদা "কল করছে" মেসেজ আর পাঠাই না
      // (ওটা সাধারণ মেসেজ-নোটিফিকেশন সাউন্ড বাজাত)
      final se = await _send(_inviteMsg!);
      if (se != null) {
        err = t('সিগন্যাল পাঠানো যায়নি (call_signals টেবিল আছে?): $se', 'Signal failed (is the call_signals table created?): $se');
        await _finish('failed');
        return;
      }
      _inviteSent = true;
      _playTone(false);
      for (final c in _outIce) {
        _send(c);
      }
      _outIce.clear();
      // উত্তর/রিং না আসা পর্যন্ত ইনভাইট বারবার পাঠাও (অ্যাপ পরে খুললেও রিং হবে)
      _resend = Timer.periodic(const Duration(seconds: 8), (_) {
        if (state.value == 'calling' && _inviteMsg != null) _send(_inviteMsg!);
      });
      _timeout = Timer(const Duration(seconds: 45), () {
        if (state.value == 'calling' || state.value == 'ringing') {
          noAnswer = true;
          end();
        }
      });
    } catch (e) {
      err = '$e';
      await _finish('failed');
    }
  }

  Future<void> accept() async {
    if (state.value != 'incoming') return;
    _stopRing();
    state.value = 'connecting';
    _startConnTimer();
    try {
      await _media();
      await _makePc();
      await _pc!.setRemoteDescription(RTCSessionDescription(offer!['sdp'] as String?, offer!['sdpType'] as String?));
      _remoteSet = true;
      for (final c in List<RTCIceCandidate>.from(_pendingIce)) {
        await _addIce(c);
      }
      _pendingIce.clear();
      final a = await _pc!.createAnswer();
      await _pc!.setLocalDescription(a);
      await _send({'type': 'answer', 'sdp': a.sdp, 'sdpType': a.type});
    } catch (e) {
      err = '$e';
      _send({'type': 'reject'});
      await _finish('failed');
    }
  }

  Future<void> handle(Map<String, dynamic> d) async {
    final type = d['type'];
    try {
      if (type == 'answer') {
        if (_pc == null || _remoteSet) return;
        await _pc!.setRemoteDescription(RTCSessionDescription(d['sdp'] as String?, d['sdpType'] as String?));
        _remoteSet = true;
        for (final c in List<RTCIceCandidate>.from(_pendingIce)) {
          await _addIce(c);
        }
        _pendingIce.clear();
        _timeout?.cancel();
        _resend?.cancel();
        _stopTone();
        if (state.value == 'calling' || state.value == 'ringing') {
          state.value = 'connecting';
          _startConnTimer();
        }
      } else if (type == 'ringing') {
        if (state.value == 'calling') state.value = 'ringing';
      } else if (type == 'ice') {
        final c = RTCIceCandidate(d['cand'] as String?, d['mid'] as String?, d['idx'] as int?);
        if (_remoteSet && _pc != null) {
          await _addIce(c);
        } else {
          _pendingIce.add(c);
        }
      } else if (type == 'share') {
        peerSharing.value = d['on'] == true;
      } else if (type == 'end' || type == 'cancel' || type == 'reject' || type == 'busy') {
        await _finish(type == 'busy' ? 'busy' : (type == 'reject' ? 'declined' : 'ended'));
      }
    } catch (_) {}
  }

  void _onConnected() {
    if (state.value == 'connected') return;
    state.value = 'connected';
    _connectedAt = DateTime.now();
    _conn?.cancel();
    _stopRing();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
    _slowT?.cancel();
    net.value = 'ok';
    _startStats();
  }

  /// কল চলার সময় নেটওয়ার্ক গেলে: Reconnecting দেখাও, ২৫ সেকেন্ডে না ফিরলে কল শেষ
  void _dropped() {
    if (_closed || _connectedAt == null) return;
    net.value = 'reconnecting';
    _lost ??= Timer(const Duration(seconds: 25), () {
      if (_closed || net.value != 'reconnecting') return;
      _send({'type': 'end'});
      _finish('lost');
    });
  }

  void _recovered() {
    _lost?.cancel();
    _lost = null;
    _stall = 0;
    _bad = 0;
    _lastRecv = -1;
    if (net.value == 'reconnecting') net.value = 'ok';
  }

  void _startStats() {
    _stats?.cancel();
    _stats = Timer.periodic(const Duration(seconds: 3), (_) => _pollStats());
  }

  /// প্রতি ৩ সেকেন্ডে দেখো: RTT বেশি / প্যাকেট লস বেশি (Slow), বা অন্যপাশের অডিও আসাই বন্ধ (Weak)
  Future<void> _pollStats() async {
    final pc = _pc;
    if (pc == null || _closed || _connectedAt == null || net.value == 'reconnecting') return;
    try {
      final reports = await pc.getStats();
      double rtt = 0;
      int recv = -1, lost = 0;
      for (final r in reports) {
        final v = r.values;
        if (r.type == 'candidate-pair' && ('${v['state']}' == 'succeeded' || '${v['nominated']}' == 'true')) {
          final x = double.tryParse('${v['currentRoundTripTime']}');
          if (x != null && x > rtt) rtt = x;
        } else if (r.type == 'inbound-rtp' && '${v['kind'] ?? v['mediaType']}' == 'audio') {
          recv = int.tryParse('${v['packetsReceived']}') ?? recv;
          lost = int.tryParse('${v['packetsLost']}') ?? lost;
        }
      }
      if (recv < 0) return;
      final first = _lastRecv < 0;
      final dRecv = recv - _lastRecv;
      final dLost = lost - _lastLost;
      _lastRecv = recv;
      _lastLost = lost;
      if (first) return;
      _stall = dRecv <= 0 ? _stall + 1 : 0;
      final total = dRecv + (dLost > 0 ? dLost : 0);
      final loss = (total > 0 && dLost > 0) ? dLost / total : 0.0;
      _bad = (rtt > 0.6 || loss > 0.08) ? _bad + 1 : 0;
      if (net.value == 'reconnecting') return;
      if (_stall >= 3) {
        net.value = 'weak';
      } else if (_bad >= 2) {
        net.value = 'slow';
      } else {
        net.value = 'ok';
      }
    } catch (_) {}
  }

  // ---------- কন্ট্রোল ----------
  void toggleMute() {
    muted.value = !muted.value;
    for (final t in local.value?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !muted.value;
    }
  }

  void toggleCam() {
    camOff.value = !camOff.value;
    for (final t in local.value?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !camOff.value;
    }
  }

  Future<void> toggleSpeaker() async {
    speaker.value = !speaker.value;
    try {
      await Helper.setSpeakerphoneOn(speaker.value);
    } catch (_) {}
  }

  /// স্ক্রিন শেয়ার: ক্যামেরার ভিডিও ট্র্যাকের জায়গায় স্ক্রিনের ট্র্যাক বসানো (নতুন করে কল সংযোগ লাগে না)
  Future<void> toggleShare() async {
    final pc = _pc;
    if (pc == null || !video) return;
    try {
      RTCRtpSender? vs;
      for (final x in await pc.getSenders()) {
        if (x.track?.kind == 'video') vs = x;
      }
      if (vs == null) return;
      if (!sharing.value) {
        final cams = local.value?.getVideoTracks();
        _camTrack = (cams != null && cams.isNotEmpty) ? cams.first : vs.track;
        final scr = await navigator.mediaDevices.getDisplayMedia({'video': {'frameRate': 15}, 'audio': false});
        _screen = scr;
        final st = scr.getVideoTracks().first;
        st.onEnded = () => _stopShare();
        await vs.replaceTrack(st);
        sharing.value = true;
        _send({'type': 'share', 'on': true});
      } else {
        await _stopShare();
      }
    } catch (_) {
      sharing.value = false;
    }
  }

  Future<void> _stopShare() async {
    if (!sharing.value && _screen == null) return;
    sharing.value = false;
    try {
      for (final x in await _pc?.getSenders() ?? <RTCRtpSender>[]) {
        if (x.track?.kind == 'video' && _camTrack != null) await x.replaceTrack(_camTrack);
      }
    } catch (_) {}
    try {
      for (final tr in _screen?.getTracks() ?? <MediaStreamTrack>[]) {
        await tr.stop();
      }
      await _screen?.dispose();
    } catch (_) {}
    _screen = null;
    try {
      _send({'type': 'share', 'on': false});
    } catch (_) {}
  }

  Future<void> switchCamera() async {
    final tr = local.value?.getVideoTracks();
    if (tr != null && tr.isNotEmpty) await Helper.switchCamera(tr.first);
  }

  // ---------- শেষ করা ----------
  /// আমি কাটলে: স্ক্রিন সাথে সাথে বন্ধ, কিন্তু "end" সিগন্যাল নিশ্চিতভাবে পৌঁছানো পর্যন্ত ৩ বার চেষ্টা
  Future<void> end() async {
    if (_closed) return;
    final was = _connectedAt != null;
    final type = was ? 'end' : (isCaller ? 'cancel' : 'reject');
    final sent = _sendReliably(type);
    await _finish(was ? 'ended' : (isCaller ? 'cancelled' : 'declined'));
    await sent;
  }

  Future<void> _sendReliably(String type) async {
    for (var i = 0; i < 3; i++) {
      if (await _send({'type': type}) == null) return;
      await Future.delayed(const Duration(milliseconds: 600));
    }
  }

  Timer? _endWatch;

  /// রিয়েলটাইম সিগন্যাল হারালেও: প্রতি ৩ সেকেন্ডে দেখে অন্য পাশ কল কেটেছে কি না
  void startEndWatch() {
    _endWatch?.cancel();
    _endWatch = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_closed) {
        _endWatch?.cancel();
        return;
      }
      try {
        final rows = await supabase
            .from('call_signals')
            .select('kind')
            .eq('call_id', callId)
            .eq('to_user', myId)
            .inFilter('kind', ['end', 'cancel', 'reject', 'busy'])
            .limit(1);
        if ((rows as List).isNotEmpty) handle({'type': rows.first['kind']});
      } catch (_) {}
    });
  }

  Future<void> _finish(String finalState) async {
    if (_closed) return;
    _closed = true;
    final was = _connectedAt != null;
    final dur = seconds.value;
    if (finalState == 'failed') {
      final m = navKey.currentContext;
      if (m != null) {
        ScaffoldMessenger.maybeOf(m)?.showSnackBar(SnackBar(content: m_text('${t('কল শুরু করা যায়নি', 'Could not start call')}: ${err ?? ''}')));
      }
    }
    _endWatch?.cancel();
    _tick?.cancel();
    _resend?.cancel();
    _conn?.cancel();
    _stats?.cancel();
    _lost?.cancel();
    _slowT?.cancel();
    _stopRing();
    try {
      for (final tr in _screen?.getTracks() ?? <MediaStreamTrack>[]) {
        await tr.stop();
      }
      await _screen?.dispose();
    } catch (_) {}
    try {
      for (final t in local.value?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await local.value?.dispose();
      await _pc?.close();
    } catch (_) {}
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {}
    state.value = finalState;
    CallService.I._clear(this);
    CallService.I.cleanup(callId);
    if (isCaller && convId != null) {
      final kind = video ? t('ভিডিও', 'video') : t('ভয়েস', 'voice');
      final text = was
          ? '${video ? '🎥' : '📞'} ${video ? 'Video' : 'Voice'} call · ${_fmt(dur)}'
          : '${video ? '🎥' : '📞'} ${t('মিসড $kind কল', 'Missed $kind call')}';
      try {
        await supabase.from('messages').insert(
            {'conversation_id': convId, 'user_id': myId, 'username': myName, 'content': text});
      } catch (_) {}
    }
  }
}

// ======================= কল স্ক্রিন =======================
class CallPage extends StatefulWidget {
  final CallSession session;
  const CallPage({super.key, required this.session});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> with SingleTickerProviderStateMixin {
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  final _lr = RTCVideoRenderer();
  final _rr = RTCVideoRenderer();
  CallSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _init();
    s.local.addListener(_bind);
    s.remote.addListener(_bind);
    s.state.addListener(_onState);
  }

  Future<void> _init() async {
    await _lr.initialize();
    await _rr.initialize();
    _bind();
  }

  void _bind() {
    _lr.srcObject = s.local.value;
    _rr.srcObject = s.remote.value;
    if (mounted) setState(() {});
  }

  void _onState() {
    const done = ['ended', 'cancelled', 'declined', 'busy', 'failed', 'lost'];
    if (done.contains(s.state.value)) {
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      });
    }
  }

  @override
  void dispose() {
    s.local.removeListener(_bind);
    s.remote.removeListener(_bind);
    s.state.removeListener(_onState);
    _lr.srcObject = null;
    _rr.srcObject = null;
    _lr.dispose();
    _rr.dispose();
    _wave.dispose();
    super.dispose();
  }

  String _status() {
    switch (s.state.value) {
      case 'calling':
      case 'ringing':
        // সামনের জন অনলাইন (বা রিং হচ্ছে) হলে Ringing, নইলে Calling
        return (s.state.value == 'ringing' || onlineUsers.value.contains(s.peerId))
            ? t('রিং হচ্ছে...', 'Ringing...')
            : t('কল হচ্ছে...', 'Calling...');
      case 'failed':
        return s.err != null ? s.err! : t('কল হয়নি', 'Call failed');
      case 'incoming':
        return s.video ? t('ইনকামিং ভিডিও কল', 'Incoming video call') : t('ইনকামিং ভয়েস কল', 'Incoming voice call');
      case 'connecting':
        return s.net.value == 'slow' ? 'Slow network, still connecting...' : t('কানেক্ট হচ্ছে...', 'Connecting...');
      case 'connected':
        final n = netLabel(s.net.value);
        return n.isEmpty ? _fmt(s.seconds.value) : '${_fmt(s.seconds.value)} • $n';
      case 'busy':
        return 'In another call';
      case 'lost':
        return 'Connection lost';
      case 'cancelled':
        return s.noAnswer ? 'No answer' : t('কল শেষ', 'Call ended');
      case 'declined':
        return t('কল কাটা হয়েছে', 'Call declined');
      default:
        return t('কল শেষ', 'Call ended');
    }
  }

  Color _statusColor() {
    if (s.state.value == 'lost' || s.state.value == 'failed' || s.net.value == 'reconnecting') return Colors.redAccent;
    if (s.net.value == 'slow' || s.net.value == 'weak' || s.state.value == 'busy') return Colors.orangeAccent;
    return Colors.white70;
  }

  Widget _inIcon(IconData icon, String label, VoidCallback onTap, Color c, double size) => Column(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c, boxShadow: [BoxShadow(color: c.withAlpha(120), blurRadius: 22)]),
            child: Icon(icon, color: Colors.white, size: size * 0.45),
          ),
        ),
        const SizedBox(height: 8),
        m.Text(label, style: const TextStyle(color: Colors.white70, fontSize: 14)),
      ]);

  // ইনকামিং কল স্ক্রিন (নিওন কার্ড ডিজাইন)
  Widget _incomingView() {
    return Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0A0618), Color(0xFF1B0B3D)])),
      child: SafeArea(
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(20),
            padding: const EdgeInsets.fromLTRB(20, 34, 20, 30),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(36),
              border: Border.all(color: const Color(0x99B65CFF), width: 1.5),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF14092E), Color(0xFF1F0F4A)]),
              boxShadow: const [BoxShadow(color: Color(0x55B65CFF), blurRadius: 40)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Stack(clipBehavior: Clip.none, children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [Color(0xFFFF6FD8), Color(0xFF7B5CFF)]),
                      boxShadow: [BoxShadow(color: Color(0x66B65CFF), blurRadius: 28)]),
                  child: Avatar(s.peerName, uid: s.peerId, radius: 62, profile: false),
                ),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(color: const Color(0xFF2BE36B), shape: BoxShape.circle, border: Border.all(color: const Color(0xFF14092E), width: 3))),
                ),
              ]),
              const SizedBox(height: 22),
              m.Text(s.peerName,
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              m.Text('📞 ${s.video ? t('ইনকামিং ভিডিও কল...', 'Incoming Video Call...') : t('ইনকামিং কল...', 'Incoming Call...')}',
                  style: const TextStyle(color: Color(0xFFCFC3F5), fontSize: 18)),
              const SizedBox(height: 22),
              AnimatedBuilder(
                animation: _wave,
                builder: (_, __) => Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: List.generate(21, (i) {
                    final h = 8 + 30 * (0.5 + 0.5 * math.sin(_wave.value * 2 * math.pi + i * 0.6)) * (1 - ((i - 10).abs() / 14));
                    return Container(
                        width: 4,
                        height: h,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(color: const Color(0xFFC36BFF), borderRadius: BorderRadius.circular(2)));
                  }),
                ),
              ),
              const SizedBox(height: 30),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.end, children: [
                _inIcon(Icons.call_end, t('কাটো', 'Decline'), s.end, const Color(0xFFE5294B), 76),
                _inIcon(Icons.message, t('মেসেজ', 'Message'), s.end, const Color(0xFF2A2347), 54),
                _inIcon(s.video ? Icons.videocam : Icons.call, t('ধরো', 'Accept'), s.accept, const Color(0xFF1FC76A), 76),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _btn(IconData icon, VoidCallback onTap, {Color? bg, bool on = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: InkResponse(
          onTap: onTap,
          child: CircleAvatar(
            radius: 30,
            backgroundColor: bg ?? (on ? Colors.white : Colors.white24),
            child: Icon(icon, color: bg != null ? Colors.white : (on ? Colors.black : Colors.white), size: 28),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (s.state.value == 'incoming') return; // রিং হচ্ছে: ব্যাকে কিছু হবে না
        CallService.I.minimize(s, context);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B141A),
        body: AnimatedBuilder(
          animation: Listenable.merge([s.state, s.remote, s.local, s.muted, s.camOff, s.speaker, s.seconds, s.net, s.sharing, s.peerSharing, onlineUsers]),
          builder: (context, _) {
            final showRemote = s.video && s.remote.value != null && s.state.value == 'connected';
            final incoming = s.state.value == 'incoming';
            if (incoming) return _incomingView();
            return Stack(children: [
              if (showRemote)
                Positioned.fill(
                    child: RTCVideoView(_rr,
                        objectFit: s.peerSharing.value
                            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)),
              if (!showRemote)
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Avatar(s.peerName, uid: s.peerId, radius: 64, profile: false),
                    const SizedBox(height: 18),
                    m.Text(s.peerName,
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    m.Text(_status(), style: TextStyle(color: _statusColor(), fontSize: 16)),
                  ]),
                ),
              if (showRemote)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        m.Text(s.peerName,
                            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                        m.Text(_status(), style: TextStyle(color: _statusColor())),
                      ]),
                    ),
                  ),
                ),
              if (s.video && s.local.value != null && !s.camOff.value && !incoming)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Container(
                      margin: const EdgeInsets.all(12),
                      width: 100,
                      height: 140,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: Colors.black),
                      child: RTCVideoView(_lr,
                          mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    ),
                  ),
                ),
              SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 28),
                    child: incoming
                        ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            _btn(Icons.call_end, s.end, bg: Colors.red),
                            const SizedBox(width: 50),
                            _btn(s.video ? Icons.videocam : Icons.call, s.accept, bg: Colors.green),
                          ])
                        : Wrap(alignment: WrapAlignment.center, runSpacing: 14, children: [
                            _btn(s.muted.value ? Icons.mic_off : Icons.mic, s.toggleMute, on: s.muted.value),
                            _btn(s.speaker.value ? Icons.volume_up : Icons.volume_down, s.toggleSpeaker,
                                on: s.speaker.value),
                            if (s.video) ...[
                              _btn(s.camOff.value ? Icons.videocam_off : Icons.videocam, s.toggleCam,
                                  on: s.camOff.value),
                              _btn(Icons.cameraswitch, s.switchCamera),
                              _btn(s.sharing.value ? Icons.stop_screen_share : Icons.screen_share, s.toggleShare,
                                  on: s.sharing.value),
                            ],
                            _btn(Icons.call_end, s.end, bg: Colors.red),
                          ]),
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}
