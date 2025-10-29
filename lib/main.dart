import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:vibration/vibration.dart';
import 'package:fl_chart/fl_chart.dart';

void main() {
  runApp(const HiddenCameraDetectorApp());
}

class HiddenCameraDetectorApp extends StatelessWidget {
  const HiddenCameraDetectorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hidden Camera Detector',
      theme: ThemeData(primarySwatch: Colors.teal),
      debugShowCheckedModeBanner: false,
      home: const MagneticScannerPage(),
    );
  }
}

class MagneticScannerPage extends StatefulWidget {
  const MagneticScannerPage({super.key});

  @override
  State<MagneticScannerPage> createState() => _MagneticScannerPageState();
}

class _MagneticScannerPageState extends State<MagneticScannerPage> {
  StreamSubscription<MagnetometerEvent>? _magnetSub;
  final AudioPlayer _audioPlayer = AudioPlayer();

  double magnitude = 0.0;
  double baseline = 0.0;
  double stdDev = 0.0;
  bool alert = false;
  bool _alertShown = false;
  bool sensorAvailable = true;

  final List<double> _window = [];
  final int windowSize = 50;

  final double kStdThreshold = 3.0;
  final double minAbsThreshold = 12.0;
  final double maxDeltaForVolume = 80.0;

  bool _audioLoaded = false;
  double _volume = 0.0;

  DateTime? _strongSignalSince;
  final Duration sustainDuration = const Duration(seconds: 2);
  final double offThresholdFactor = 0.6;

  @override
  void initState() {
    super.initState();
    _initAudio();
    Future.delayed(const Duration(seconds: 1), _listenMagnetometer);
  }

  Future<void> _initAudio() async {
    await _audioPlayer.setReleaseMode(ReleaseMode.loop);
    await _audioPlayer.setSource(AssetSource('alarm_loop.wav'));
    await _audioPlayer.setVolume(0.0);
    _audioLoaded = true;
  }

  void _listenMagnetometer() {
    if (Platform.isIOS) {
      setState(() => sensorAvailable = false);
      return;
    }

    try {
      // Sử dụng magnetometerEventStream() thay vì deprecated magnetometerEvents
      _magnetSub = SensorsPlatform.instance
          .magnetometerEventStream()
          .listen((event) async {
        final mag = sqrt(event.x * event.x + event.y * event.y + event.z * event.z);

        // smoothing
        _window.add(mag);
        if (_window.length > windowSize) {
          _window.removeAt(0);
        }

        final mean = _window.reduce((a, b) => a + b) / _window.length;
        double sumSq = 0;
        for (var val in _window) {
          sumSq += pow(val - mean, 2);
        }
        final sd = sqrt(sumSq / _window.length);

        setState(() {
          magnitude = mag;
          baseline = mean;
          stdDev = sd;
        });

        final delta = (magnitude - baseline).clamp(0.0, maxDeltaForVolume);
        final onThreshold = max(minAbsThreshold, kStdThreshold * stdDev);
        final offThreshold = onThreshold * offThresholdFactor;

        final now = DateTime.now();
        final isStrongNow = delta > onThreshold;
        final isWeakNow = delta < offThreshold;

        if (isStrongNow) {
          _strongSignalSince ??= now;
          if (now.difference(_strongSignalSince!) > sustainDuration && !alert) {
            setState(() => alert = true);
            _triggerAlert();
            debugPrint("⚠️ ALERT: Detected sustained signal Δ=${delta.toStringAsFixed(2)} µT");
          }
        } else if (isWeakNow) {
          _strongSignalSince = null;
          if (alert) {
            setState(() {
              alert = false;
              _alertShown = false;
            });
          }
        }

        // Adjust audio volume efficiently
        double newVol = alert ? (delta / maxDeltaForVolume).clamp(0.2, 1.0) : 0.0;
        if ((newVol - _volume).abs() > 0.05 && _audioLoaded) {
          _volume = newVol;
          if (_volume > 0.05) {
            await _audioPlayer.resume();
          } else {
            await _audioPlayer.pause();
          }
          await _audioPlayer.setVolume(_volume);
        }
      });
    } catch (e) {
      debugPrint("❌ Magnetometer stream error: $e");
      setState(() => sensorAvailable = false);
    }
  }

  void _triggerAlert() async {
    if (await Vibration.hasVibrator()) {
      Vibration.vibrate(duration: 500);
    }

    if (!_alertShown) {
      _alertShown = true;
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text("⚠️ Cảnh báo!"),
          content: const Text("Từ trường bất thường phát hiện!"),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _alertShown = false;
              },
              child: const Text("OK"),
            )
          ],
        ),
      );
    }
  }

  void _recalibrate() {
    _window.clear();
    setState(() {
      baseline = 0;
      stdDev = 0;
      alert = false;
      _alertShown = false;
    });
  }

  @override
  void dispose() {
    _magnetSub?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }
  

  @override
  Widget build(BuildContext context) {
    if (!sensorAvailable) {
      return Scaffold(
        appBar: AppBar(title: const Text("Hidden Camera Detector")),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              "⚠️ Thiết bị không hỗ trợ cảm biến từ trường.\n"
              "Ứng dụng vẫn chạy giao diện nhưng không phát hiện được từ trường.\n\n"
              "Thử lại trên thiết bị Android có cảm biến từ.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
          ),
        ),
      );
    }

    final color = alert ? Colors.red : Colors.green;
    final status =
        alert ? "🚨 CẢNH BÁO: Phát hiện từ trường bất thường!" : "✅ An toàn";

    return Scaffold(
      appBar: AppBar(title: const Text("Hidden Camera Detector")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Card(
              elevation: 4,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                title: Text(
                  status,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, color: color, fontSize: 18),
                ),
                subtitle: Text(
                  "Từ trường: ${magnitude.toStringAsFixed(2)} µT\n"
                  "Trung bình: ${baseline.toStringAsFixed(2)} µT\n"
                  "Độ lệch chuẩn: ${stdDev.toStringAsFixed(2)} µT\n"
                  "Âm lượng: ${(_volume * 100).toStringAsFixed(0)}%",
                ),
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      alert ? Icons.warning_rounded : Icons.wifi_tethering,
                      size: 100,
                      color: alert ? Colors.redAccent : Colors.teal,
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 150,
                      child: LineChart(
                        LineChartData(
                          minY: 0,
                          maxY: 200,
                          lineBarsData: [
                            LineChartBarData(
                              spots: _window
                                  .asMap()
                                  .entries
                                  .map((e) => FlSpot(e.key.toDouble(), e.value))
                                  .toList(),
                              isCurved: true,
                              color: Colors.teal,
                              dotData: FlDotData(show: false),
                              belowBarData: BarAreaData(show: false),
                            ),
                          ],
                          titlesData: FlTitlesData(show: false),
                          gridData: FlGridData(show: false),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      "Di chuyển điện thoại gần khu vực nghi ngờ có camera ẩn\n"
                      "Ứng dụng sẽ cảnh báo nếu phát hiện từ trường bất thường.",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text("Calibrate lại môi trường"),
              onPressed: _recalibrate,
            ),
          ],
        ),
      ),
    );
  }
}
