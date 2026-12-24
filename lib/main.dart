import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'speed.dart';

const teal = Color(0xFF19C3B1), alert = Color(0xFFFF5A4F);
final m = SpeedModel();
String t(String ar, String en) => m.arabic ? ar : en;
String get unit => m.mph ? t('ميل/س', 'mph') : t('كم/س', 'km/h');
String clock(int s) => '${s ~/ 3600}:${(s ~/ 60 % 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WakelockPlus.enable();
  m.init();
  runApp(ListenableBuilder(
    listenable: m,
    builder: (_, __) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(m.arabic ? 'ar' : 'en'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: teal,
          brightness: m.dark ? Brightness.dark : Brightness.light,
          surface: m.dark ? const Color(0xFF07161D) : const Color(0xFFF3F8F8),
        ),
      ),
      home: const Home(),
    ),
  ));
}

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) {
          final c = Theme.of(context).colorScheme;
          final msg = switch (m.state) {
            GpsState.ok => null,
            GpsState.searching => t('جارٍ البحث عن إشارة GPS', 'Searching for GPS signal'),
            GpsState.serviceOff => t('شغّل خدمة الموقع ثم أعد المحاولة', 'Turn on location, then retry'),
            GpsState.denied => t('اسمح للتطبيق بالوصول إلى الموقع', 'Allow location access'),
          };
          return Scaffold(
            appBar: AppBar(title: Text(t('مساري', 'Masari')), actions: [
              IconButton(
                  tooltip: 'HUD',
                  icon: const Icon(Icons.flip),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Hud()))),
              IconButton(
                  tooltip: t('الإعدادات', 'Settings'),
                  icon: const Icon(Icons.tune),
                  onPressed: () => showModalBottomSheet(context: context, builder: (_) => const Settings())),
            ]),
            body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(20), children: [
                if (msg != null) Text(msg, textAlign: TextAlign.center),
                if (m.state == GpsState.denied || m.state == GpsState.serviceOff)
                  Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
                    FilledButton(onPressed: m.start, child: Text(t('أعد المحاولة', 'Retry'))),
                    TextButton(
                        onPressed: m.state == GpsState.denied ? Geolocator.openAppSettings : Geolocator.openLocationSettings,
                        child: Text(t('فتح الإعدادات', 'Open settings'))),
                  ]),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: CustomPaint(
                        painter: Gauge(m.shown, m.mph ? 160 : 240, m.over ? alert : teal, c.outlineVariant),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('${m.shown.round()}',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(fontSize: 108, fontWeight: FontWeight.w800, color: m.over ? alert : c.onSurface)),
                          Text(unit, style: const TextStyle(fontSize: 20)),
                        ]),
                      ),
                    ),
                  ),
                ),
                for (final (label, value) in [
                  (t('أقصى سرعة', 'Max speed'), '${(m.max * m.factor).round()} $unit'),
                  (t('متوسط السرعة أثناء الحركة', 'Moving average'), '${m.average.round()} $unit'),
                  (t('المسافة', 'Distance'), '${m.distance.toStringAsFixed(2)} ${m.mph ? t('ميل', 'mi') : t('كم', 'km')}'),
                  (t('زمن الحركة', 'Moving time'), clock(m.moving)),
                  (t('زمن التوقف', 'Stopped time'), clock(m.stopped)),
                ])
                  ListTile(title: Text(label), trailing: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: m.reset, child: Text(t('تصفير العدادات', 'Reset counters'))),
              ]),
            ),
          );
        },
      );
}

class Gauge extends CustomPainter {
  Gauge(this.value, this.top, this.color, this.track);
  final double value, top;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(12);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 18..strokeCap = StrokeCap.round;
    canvas.drawArc(r, pi * .75, pi * 1.5, false, p..color = track);
    final f = (value / top).clamp(0.0, 1.0);
    if (f > 0) canvas.drawArc(r, pi * .75, pi * 1.5 * f, false, p..color = color);
  }

  @override
  bool shouldRepaint(Gauge old) => old.value != value || old.color != color || old.track != track;
}

class Hud extends StatelessWidget {
  const Hud({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.pop(context),
          child: ListenableBuilder(
            listenable: m,
            builder: (_, __) => Transform.flip(
              flipY: true, // mirrored for windscreen reflection
              child: SizedBox.expand(
                child: FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(children: [
                      Text(m.state == GpsState.ok ? '${m.shown.round()}' : '--',
                          style: TextStyle(fontSize: 160, fontWeight: FontWeight.w900, color: m.over ? alert : teal)),
                      Text(unit, style: const TextStyle(fontSize: 28, color: Colors.white)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class Settings extends StatelessWidget {
  const Settings({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (_, __) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            SwitchListTile(title: Text(t('ميل في الساعة', 'Miles per hour')), value: m.mph, onChanged: (v) => m.save(mphV: v)),
            SwitchListTile(title: const Text('العربية'), value: m.arabic, onChanged: (v) => m.save(arV: v)),
            SwitchListTile(title: Text(t('الوضع الداكن', 'Dark mode')), value: m.dark, onChanged: (v) => m.save(darkV: v)),
            ListTile(
              title: Text(m.limit == 0 ? t('تنبيه السرعة متوقف', 'Speed alert off') : '${t('حد السرعة', 'Speed limit')}: ${m.limit} $unit'),
              subtitle: Slider(
                  max: 200, divisions: 40, value: m.limit.clamp(0, 200).toDouble(),
                  onChanged: (v) => m.save(limitV: v.round())),
            ),
          ]),
        ),
      );
}
