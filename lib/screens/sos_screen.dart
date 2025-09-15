import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:uuid/uuid.dart';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/sos_message.dart';
import '../widgets/safety_map.dart';

const _green = Color(0xFF597E52); // your mint-green
const _bg = Color(0xFF151515);

extension _UiGaps on num {
  SizedBox get h => SizedBox(height: toDouble());
  SizedBox get w => SizedBox(width: toDouble());
}

const Strategy strategy = Strategy.P2P_CLUSTER;

class SosScreen extends StatefulWidget {
  const SosScreen({Key? key}) : super(key: key);

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  late final String myId;

  // NOTE: de-dupe now uses id:type (sos/ack)
  final Set<String> seenMessages = {};
  final Map<String, ConnectionInfo> connected = {};
  final Set<String> requestedConnections = {};
  final Set<String> connectingNow = {};

  // Lifecycle guards
  bool _isAdvertising = false;
  bool _isDiscovering = false;
  Timer? _advTimer;

  // Last outbound (SOS or ACK) – sent to any newly connected peer
  String? _pendingJson; // utf8 JSON of last message we want the mesh to carry

  // ===== Helpers =====
  String _seenKey(SOSMessage m) => '${m.id}:${m.ack ? "ack" : "sos"}';

  bool _isAlreadyConnectedError(Object e) {
    if (e is PlatformException) {
      final msg = '${e.message}${e.details}';
      return msg.contains('8003') ||
          msg.contains('ALREADY_CONNECTED_TO_ENDPOINT');
    }
    return false;
  }

  void _sendPendingTo(String id) {
    if (_pendingJson == null) return;
    try {
      Nearby().sendBytesPayload(id, utf8.encode(_pendingJson!));
      debugPrint("[$myId] 🚀 Sent pending to $id (already connected)");
    } catch (e) {
      debugPrint("[$myId] ⚠️ sendBytesPayload to $id failed: $e");
    }
  }
  // =========================

  @override
  void initState() {
    super.initState();
    myId = "Device-${DateTime.now().millisecondsSinceEpoch}";
    _requestPermissionsAndStart();
  }

  @override
  void dispose() {
    _advTimer?.cancel();
    try {
      Nearby().stopAdvertising();
    } catch (_) {}
    try {
      Nearby().stopDiscovery();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _requestPermissionsAndStart() async {
    final statuses =
        await [
          Permission.location,
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
          Permission.nearbyWifiDevices,
        ].request();

    final allGranted = statuses.values.every((s) => s.isGranted);
    if (!allGranted) {
      debugPrint("[$myId] ❌ Permissions denied, cannot start Nearby.");
      return;
    }
    await _startDiscovery();
  }

  Future<void> _startDiscovery() async {
    if (_isDiscovering) return;
    _isDiscovering = true;

    try {
      await Nearby().startDiscovery(
        myId,
        strategy,
        onEndpointFound: (id, name, serviceId) async {
          if (connected.containsKey(id) ||
              requestedConnections.contains(id) ||
              connectingNow.contains(id)) {
            return;
          }

          requestedConnections.add(id);
          connectingNow.add(id);

          debugPrint("[$myId] 🔎 Found $id ($name), requesting connection...");
          try {
            await Nearby().requestConnection(
              myId,
              id,
              onConnectionInitiated: _onConnInit,
              onConnectionResult: (eid, status) {
                debugPrint("[$myId] Connection result with $eid => $status");
                connectingNow.remove(eid);
                switch (status) {
                  case Status.CONNECTED:
                    break;
                  case Status.REJECTED:
                  case Status.ERROR:
                    requestedConnections.remove(eid);
                    connected.remove(eid);
                    break;
                }
              },
              onDisconnected: (eid) {
                debugPrint("[$myId] 🔌 Disconnected from $eid");
                connected.remove(eid);
                requestedConnections.remove(eid);
                connectingNow.remove(eid);
                setState(() {});
              },
            );
          } catch (e) {
            debugPrint("[$myId] requestConnection error for $id: $e");
            connectingNow.remove(id);

            if (_isAlreadyConnectedError(e)) {
              requestedConnections.add(id);
              _sendPendingTo(id);
              _forwardPendingToAll();
            } else {
              requestedConnections.remove(id);
            }
          }
        },
        onEndpointLost: (id) {
          debugPrint("[$myId] Lost endpoint $id");
          connected.remove(id);
          requestedConnections.remove(id);
          connectingNow.remove(id);
          setState(() {});
        },
      );
    } catch (e) {
      debugPrint("[$myId] Discovery error: $e");
    }
  }

  Future<void> _startAdvertisingTemporary(SOSMessage msg) async {
    await _stopAdvertisingIfAny();

    _pendingJson = jsonEncode(msg.toJson());

    try {
      _isAdvertising = true;
      await Nearby().startAdvertising(
        myId,
        strategy,
        onConnectionInitiated: _onConnInit,
        onConnectionResult: (id, status) {
          debugPrint(
            "[$myId] Advertising connection result with $id => $status",
          );
        },
        onDisconnected: (id) {
          connected.remove(id);
          setState(() {});
        },
      );

      debugPrint("[$myId] 📢 Started advertising SOS ${msg.id}");

      _forwardPendingToAll();

      _advTimer?.cancel();
      _advTimer = Timer(const Duration(seconds: 20), () async {
        await _stopAdvertisingIfAny();
        debugPrint("[$myId] 📴 Stopped advertising SOS ${msg.id}");
      });
    } catch (e) {
      debugPrint("[$myId] Advertising error: $e");
      await _stopAdvertisingIfAny();
    }
  }

  Future<void> _stopAdvertisingIfAny() async {
    if (_isAdvertising) {
      try {
        await Nearby().stopAdvertising();
      } catch (_) {}
      _advTimer?.cancel();
      _isAdvertising = false;
    }
  }

  void _onConnInit(String id, ConnectionInfo info) {
    requestedConnections.add(id);

    debugPrint(
      "[$myId] 🔗 Connection initiated with $id (${info.endpointName})",
    );
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: (endpointId, payload) {
        if (payload.type == PayloadType.BYTES) {
          try {
            final msg = SOSMessage.fromJson(utf8.decode(payload.bytes!));
            debugPrint(
              "[$myId] 📥 Received ${msg.ack ? "ACK" : "SOS"} ${msg.id} from $endpointId",
            );
            _handleMessage(endpointId, msg);
          } catch (e) {
            debugPrint(
              "[$myId] ⚠️ Failed to parse payload from $endpointId: $e",
            );
          }
        }
      },
    );

    connected[id] = info;
    setState(() {});
    _sendPendingTo(id);
  }

  Future<void> _handleMessage(String endpointId, SOSMessage msg) async {
    final key = _seenKey(msg);
    if (seenMessages.contains(key)) {
      debugPrint(
        "[$myId] 🔁 Ignored duplicate ${msg.ack ? "ACK" : "SOS"} ${msg.id}",
      );
      return;
    }
    seenMessages.add(key);

    if (msg.ack) {
      debugPrint("[$myId] ✅ Received ACK ${msg.id}");
      _pendingJson = jsonEncode(msg.toJson());
      _forwardPendingToAll(excludeId: endpointId);
      return;
    }

    debugPrint("[$myId] Processing SOS ${msg.id} (TTL=${msg.ttl})");

    bool uploaded = false;
    if (await _hasInternet()) {
      uploaded = await _uploadSOS(msg);
    }

    if (uploaded) {
      final ack = msg.copyWith(ack: true);
      _pendingJson = jsonEncode(ack.toJson());
      _forwardPendingToAll();
      return;
    } else if (msg.ttl > 0) {
      debugPrint(
        "[$myId] 🚫 No internet or upload failed — rebroadcasting SOS ${msg.id}",
      );
      final fwd = msg.copyWith(ttl: msg.ttl - 1);
      _pendingJson = jsonEncode(fwd.toJson());
      _forwardPendingToAll(excludeId: endpointId);
      await _startAdvertisingTemporary(fwd);
    } else {
      debugPrint("[$myId] ❌ Dropped SOS ${msg.id} (TTL expired)");
    }
  }

  void _forwardPendingToAll({String? excludeId}) {
    if (_pendingJson == null) return;
    final data = utf8.encode(_pendingJson!);
    for (final entry in connected.entries) {
      if (entry.key == excludeId) continue;
      Nearby().sendBytesPayload(entry.key, data);
      debugPrint("[$myId] ➡️ Forwarded pending to ${entry.key}");
    }
  }

  Future<bool> _uploadSOS(SOSMessage msg) async {
    try {
      final res = await http
          .post(
            Uri.parse("https://524087f9189e.ngrok-free.app/api/sos"),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(msg.toJson()),
          )
          .timeout(const Duration(seconds: 4));

      final ok = res.statusCode >= 200 && res.statusCode < 300;
      if (!ok) {
        debugPrint("[$myId] ❌ SOS upload HTTP ${res.statusCode}");
      } else {
        debugPrint("[$myId] ✅ Uploaded SOS ${msg.id}");
      }
      return ok;
    } catch (e) {
      debugPrint("[$myId] ❌ SOS upload error: $e");
      return false;
    }
  }

  Future<bool> _hasInternet({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final conn = await Connectivity().checkConnectivity();
    if (conn == ConnectivityResult.none) return false;

    try {
      final lookup = await InternetAddress.lookup(
        'example.com',
      ).timeout(timeout);
      if (lookup.isEmpty || lookup.first.rawAddress.isEmpty) return false;
    } catch (_) {
      return false;
    }

    try {
      final resp = await http
          .get(Uri.parse('https://www.google.com/generate_204'))
          .timeout(timeout);
      return resp.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<void> _triggerSOS() async {
    final sos = SOSMessage(
      id: const Uuid().v4(),
      src: myId,
      ttl: 6,
      body: "🚨 SOS at ${DateTime.now().toIso8601String()}",
      ack: false,
    );

    _pendingJson = jsonEncode(sos.toJson());

    bool uploaded = false;
    if (await _hasInternet()) {
      uploaded = await _uploadSOS(sos);
    }

    if (uploaded) {
      debugPrint("[$myId] 📡 SOS uploaded directly: ${sos.id}");
      _forwardPendingToAll();
    } else {
      debugPrint(
        "[$myId] 📡 Upload failed or no internet — falling back to mesh.",
      );
      _forwardPendingToAll();
      await _startAdvertisingTemporary(sos);
    }
  }

  // ---------- UI (only) ----------
  @override
  Widget build(BuildContext context) {
    final meshHops = 2; // label only
    final online = true; // label only

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Welcome, Meghana',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              8.h,
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Colors.orange,
                      shape: BoxShape.circle,
                    ),
                  ),
                  8.w,
                  Flexible(
                    child: const Text(
                      'In risk Zone   जोखिम क्षेत्र में',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              16.h,

              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _StatusCard(
                        title: 'Online',
                        subtitle: '',
                        leading: Icons.wifi,
                        surface: _green,
                        on: online,
                      ),
                    ),
                    12.w,
                    Expanded(
                      child: _StatusCard(
                        title: 'Mesh: ${meshHops}hops',
                        subtitle: '',
                        leading: Icons.radar,
                        surface: _green,
                        on: true,
                        dotColor: Colors.blueAccent,
                      ),
                    ),
                  ],
                ),
              ),
              16.h,

              SafetyMap(height: 300, surfaceColor: _green),
              20.h,

              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.call, size: 22),
                  onPressed: _triggerSOS,
                  label: Column(
                    children: const [
                      Text(
                        'SOS PANIC',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text('मदद', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE53935),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              8.h,
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.title,
    required this.leading,
    required this.surface,
    this.subtitle,
    this.on = true,
    this.dotColor,
  });

  final String title;
  final String? subtitle;
  final IconData leading;
  final Color surface;
  final bool on;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(leading, color: Colors.black87, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color:
                            dotColor ??
                            (on ? Colors.lightGreenAccent : Colors.redAccent),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: const TextStyle(color: Colors.black87, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
