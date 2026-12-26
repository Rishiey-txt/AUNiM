import 'dart:convert';

import 'package:aunim/core/theme.dart';
import 'package:aunim/features/caregiver/patient_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('profile draft survives tab changes and a failed save', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final patient = <String, dynamic>{
      'id': 'test-patient',
      'role': 'admin',
      'display_name': 'Example Patient',
      'timezone': 'Asia/Kolkata',
      'sos_policy': {'escalate_after_min': 2},
    };
    final requests = <Map<String, dynamic>>[];

    Widget profile(String key) => ProviderScope(
      child: MaterialApp(
        theme: buildTheme(brightness: Brightness.light),
        home: Scaffold(
          body: PatientPage(key: ValueKey(key), patient: patient),
        ),
      ),
    );

    await http.runWithClient(
      () async {
        await tester.pumpWidget(profile('first'));
        final birthDate = find.widgetWithText(
          TextField,
          'Date of birth (YYYY-MM-DD)',
        );
        await tester.ensureVisible(birthDate);
        await tester.enterText(birthDate, '1952-05-14');
        await tester.tap(find.text('Health info'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Basic info'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(birthDate).controller!.text,
          '1952-05-14',
        );
        expect(requests, isEmpty);

        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Save changes'),
              )
              .onPressed,
          isNotNull,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();
        expect(requests, hasLength(2));
        expect(requests.last, {
          'date_of_birth': '1952-05-14',
          'birth_year': 1952,
        });
        expect(find.text('Patient details saved'), findsOneWidget);

        await tester.pumpWidget(profile('reopened'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(birthDate).controller!.text,
          '1952-05-14',
        );
      },
      () => MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/v1/patients/test-patient');
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        if (requests.length == 1) return http.Response('{}', 503);
        patient.addAll(requests.last);
        return http.Response(jsonEncode(patient), 200);
      }),
    );
  });
}
