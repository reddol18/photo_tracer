// #36: 정리가 시작·끝나는 틱(status의 running이 바뀜)에는 1분을 기다리지 않고 runs를 바로 다시 읽고,
// 기록이 달라지면 진단 화면이 당기지 않아도 새 기록을 보여 준다. 채널은 목으로 둔다(폰 없이 PC에서).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_tracer/main.dart';

final day = DateTime(2026, 10, 12, 22, 0).millisecondsSinceEpoch;

late Map<String, dynamic> st;
late List<Map<String, dynamic>> runsDb;
late int runsCalls;
late int fakeCalls;

Future<Object?> fake(MethodCall call) async {
  switch (call.method) {
    case 'status':
      return st;
    case 'runs':
      runsCalls++;
      return runsDb;
    case 'fakeCounts':
      fakeCalls++;
      return [1, 2];
  }
  return null;
}

Map<String, dynamic> run(int photos, {int? end}) => {
      'mode': 'manual', 'start': day, 'end': end, 'last': day + 1000, 'stop': end == null ? null : '다 끝남',
      'photos': photos, 'faces': 3, 'vectors': 4, 'rests': 0, 'max_temp': 36.5,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    Status.i.resetForTest();
    st = {'photos_permission': true, 'running': true, 'scan_phase': null, 'people_gen': 0, 'segments_gen': 0};
    runsDb = [run(11)];
    runsCalls = 0;
    fakeCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, fake);
    await Status.i.refresh(); // 기준(첫 틱은 runs도 읽는다)
  });

  tearDown(() {
    Status.i.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('running이 그대로면 20틱 전에는 runs를 다시 읽지 않는다', () async {
    final n = runsCalls;
    for (var i = 0; i < 5; i++) {
      await Status.i.refresh();
    }
    expect(runsCalls, n);
  });

  test('running true→false가 되면 그 틱에 runs를 다시 읽고, 달라졌으면 runsGen을 올린다', () async {
    final g0 = Status.i.runsGen;
    await Status.i.refresh();
    final n = runsCalls;
    runsDb = [run(22, end: day + 5000)];
    st = {...st, 'running': false};
    await Status.i.refresh();
    expect(runsCalls, n + 1);
    expect(Status.i.runs.first['photos'], 22);
    expect(Status.i.runsGen, g0 + 1);
  });

  test('다시 읽은 기록이 같으면 runsGen은 그대로', () async {
    final g0 = Status.i.runsGen;
    st = {...st, 'running': false};
    await Status.i.refresh();
    expect(Status.i.runsGen, g0);
  });

  test('false→true(시작)에도 바로 다시 읽는다', () async {
    st = {...st, 'running': false};
    await Status.i.refresh();
    final n = runsCalls;
    st = {...st, 'running': true};
    await Status.i.refresh();
    expect(runsCalls, n + 1);
  });

  testWidgets('정리가 끝나면 진단 화면이 당기지 않아도 새 기록을 보여 준다', (t) async {
    t.view.physicalSize = const Size(390, 1400) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    await t.pump();
    await t.pump();
    expect(find.textContaining('11장 · 얼굴'), findsOneWidget);
    final f0 = fakeCalls;

    runsDb = [run(22, end: day + 5000)];
    st = {...st, 'running': false};
    await t.runAsync(() => Status.i.refresh());
    await t.pump();
    await t.pump();
    expect(find.textContaining('22장 · 얼굴'), findsOneWidget);
    expect(find.textContaining('11장 · 얼굴'), findsNothing);
    expect(fakeCalls, f0 + 1); // fakeCounts도 함께 다시 읽는다

    // 화면을 닫으면 더는 듣지 않는다
    await t.pumpWidget(const SizedBox());
    runsDb = [run(33)];
    st = {...st, 'running': true};
    await t.runAsync(() => Status.i.refresh());
    expect(fakeCalls, f0 + 1);
  });
}
