import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GpsState { searching, ok, serviceOff, denied }

class SpeedModel extends ChangeNotifier {
  GpsState state = GpsState.searching;
  double speed = 0, max = 0, meters = 0; // m/s, m/s, m
  int moving = 0, stopped = 0; // seconds
  bool mph = false, arabic = true, dark = true;
  int limit = 120; // in display unit, 0 = off

  Position? _last;
  DateTime? _fixAt;
  int _overSeconds = 0;
  StreamSubscription<Position>? _sub;
  Timer? _timer;
  SharedPreferences? _prefs;
  final _player = AudioPlayer();
  late final Uint8List _beep = _wav();

  double get factor => mph ? 2.236936 : 3.6;
  double get shown => speed * factor;
  bool get over => limit > 0 && shown > limit;
  double get distance => meters / (mph ? 1609.344 : 1000);
  double get average => moving == 0 ? 0 : meters / moving * factor;

  Future<void> init() async {
    final p = _prefs = await SharedPreferences.getInstance();
    mph = p.getBool('mph') ?? false;
    arabic = p.getBool('ar') ?? true;
    dark = p.getBool('dark') ?? true;
    limit = p.getInt('limit') ?? 120;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    await start();
  }

  Future<void> start() async {
    await _sub?.cancel();
    state = GpsState.searching;
    notifyListeners();
    if (!await Geolocator.isLocationServiceEnabled()) return _set(GpsState.serviceOff);
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      return _set(GpsState.denied);
    }
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        intervalDuration: const Duration(seconds: 1),
      ),
    ).listen(_onFix, onError: (_) => _set(GpsState.serviceOff));
  }

  void _set(GpsState s) {
    state = s;
    speed = 0;
    _last = null;
    notifyListeners();
  }

  void _onFix(Position p) {
    if (p.accuracy > 25) return; // weak reading
    final v = p.speed < 1 ? 0.0 : p.speed;
    final last = _last;
    if (last != null && v > 0 && p.timestamp.difference(last.timestamp).inSeconds <= 10) {
      meters += Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude);
    }
    _last = p;
    _fixAt = DateTime.now();
    speed = v;
    if (v > max) max = v;
    state = GpsState.ok;
    notifyListeners();
  }

  void _tick() {
    if (state != GpsState.ok) return;
    if (DateTime.now().difference(_fixAt!).inSeconds > 5) return _set(GpsState.searching);
    speed > 0 ? moving++ : stopped++;
    if (over) {
      if (_overSeconds++ % 5 == 0) _player.play(BytesSource(_beep, mimeType: 'audio/wav'));
    } else {
      _overSeconds = 0;
    }
    notifyListeners();
  }

  void reset() {
    max = meters = 0;
    moving = stopped = 0;
    notifyListeners();
  }

  void save({bool? mphV, bool? arV, bool? darkV, int? limitV}) {
    if (mphV != null && mphV != mph) {
      limit = (limit * (mphV ? 0.621371 : 1.609344) / 5).round() * 5;
      mph = mphV;
    }
    arabic = arV ?? arabic;
    dark = darkV ?? dark;
    limit = limitV ?? limit;
    _prefs?..setBool('mph', mph)..setBool('ar', arabic)..setBool('dark', dark)..setInt('limit', limit);
    notifyListeners();
  }

  // 0.4 s, 880 Hz, 16-bit mono
  static Uint8List _wav() {
    const rate = 8000, n = 3200;
    final d = ByteData(44 + n * 2);
    void tag(int o, String s) {
      for (var i = 0; i < 4; i++) {
        d.setUint8(o + i, s.codeUnitAt(i));
      }
    }
    void u32(int o, int v) => d.setUint32(o, v, Endian.little);
    void u16(int o, int v) => d.setUint16(o, v, Endian.little);
    tag(0, 'RIFF'); u32(4, 36 + n * 2); tag(8, 'WAVE'); tag(12, 'fmt ');
    u32(16, 16); u16(20, 1); u16(22, 1); u32(24, rate); u32(28, rate * 2);
    u16(32, 2); u16(34, 16); tag(36, 'data'); u32(40, n * 2);
    for (var i = 0; i < n; i++) {
      d.setInt16(44 + i * 2, (sin(2 * pi * 880 * i / rate) * 24000).round(), Endian.little);
    }
    return d.buffer.asUint8List();
  }
}
