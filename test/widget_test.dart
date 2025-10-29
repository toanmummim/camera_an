import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hidden_camera_detector/main.dart'; // sửa theo đúng tên package

void main() {
  testWidgets('App builds without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const HiddenCameraDetectorApp());
    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('Hidden Camera Detector'), findsWidgets);
  });
}
