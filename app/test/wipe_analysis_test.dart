// #42: 설정의 '분석 결과 지우기' — 확인 대화 상자 문구, 취소면 채널을 부르지 않고, 지우기면 'wipeAnalysis'를 부른다.
// 지운 기록(runs mode 'wipe')은 진단 화면에 한 줄로 보인다. 최근 검색어도 지운다(검색 화면이 다시 읽는다).
// 진단 화면의 개발용 항목은 릴리스에서 숨긴다. 채널은 목으로 둔다(폰 없이 PC에서).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_tracer/main.dart';

final day = DateTime(2026, 12, 4, 21, 30).millisecondsSinceEpoch;

late List<String> calls;
late Object? wipeResult;
late List<Map<String, dynamic>> runsDb;
late Map<String, String> uiPrefs; // Kotlin ui prefs 흉내

Future<Object?> fake(MethodCall call) async {
  calls.add(call.method);
  switch (call.method) {
    case 'pref':
      return uiPrefs[(call.arguments as Map)['key']];
    case 'people':
      return [];
    case 'status':
      return {'photos_permission': true, 'battery_exempt': true, 'running': false, 'night_on': true, 'scan_phase': null,
        'people_gen': 0, 'segments_gen': 0, 'photos': 10, 'faces_done': 10, 'vec_done': 3, 'vec_needed': 3};
    case 'runs':
      return runsDb;
    case 'fakeCounts':
      return [0, 0];
    case 'gender':
      return null;
    case 'wipeAnalysis':
      final r = wipeResult;
      if (r is PlatformException) throw r;
      return r;
  }
  return null;
}

Future<void> openSettings(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 1400) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.runAsync(() => Status.i.refresh());
  await t.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsPage())));
  await t.pump();
}

Future<void> openDialog(WidgetTester t) async {
  await t.tap(find.text('분석 결과 지우기'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Finder inDialog(String s) => find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(s));

FilledButton wipeButton(WidgetTester t) => t.widget<FilledButton>(find.byType(FilledButton));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Status.i.resetForTest();
    calls = [];
    wipeResult = {'ok': true, 'photos': 10, 'faces': 4, 'vectors': 3, 'people': 1};
    runsDb = [];
    uiPrefs = {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, fake);
  });

  tearDown(() {
    Status.i.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('대화 상자가 지워지는 것과 남는 것을 알리고, 지우기는 잠깐 뒤에 눌린다', (t) async {
    await openSettings(t);
    expect(find.text('분석 결과 지우기'), findsOneWidget);
    await openDialog(t);
    expect(find.text('분석 결과를 지울까요?'), findsOneWidget);
    expect(inDialog('얼굴·장면 분석'), findsOneWidget);
    expect(inDialog('인물 이름·관계·나이'), findsOneWidget);
    expect(inDialog('인물 묶기 수정'), findsOneWidget);
    expect(inDialog('최근 검색어'), findsOneWidget);
    expect(inDialog('원본 사진은 그대로'), findsOneWidget);
    expect(inDialog('충전 중인 밤에'), findsOneWidget);
    expect(find.text('취소'), findsOneWidget);
    expect(find.text('지우기 (${WipeDialog.wait})'), findsOneWidget);
    expect(wipeButton(t).onPressed, isNull);
    await t.pump(const Duration(seconds: WipeDialog.wait));
    expect(find.text('지우기'), findsOneWidget);
    expect(wipeButton(t).onPressed, isNotNull);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
  });

  testWidgets('취소하면 채널을 부르지 않는다', (t) async {
    await openSettings(t);
    await openDialog(t);
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
    expect(find.text('분석 결과를 지울까요?'), findsNothing);
    expect(calls, isNot(contains('wipeAnalysis')));
  });

  testWidgets('기다리는 동안 누른 지우기는 아무 일도 하지 않는다', (t) async {
    await openSettings(t);
    await openDialog(t);
    await t.tap(find.byType(FilledButton));
    await t.pump();
    expect(find.text('분석 결과를 지울까요?'), findsOneWidget);
    expect(calls, isNot(contains('wipeAnalysis')));
    await t.tap(find.text('취소'));
    await t.pumpAndSettle();
  });

  testWidgets("지우기를 누르면 'wipeAnalysis'를 부르고 끝나면 알리며 화면들에 다시 읽게 한다", (t) async {
    await openSettings(t);
    final pv = peopleVersion.value, sv = segmentsVersion.value, rv = recentVersion.value;
    mergedPeople[5] = 3;
    await openDialog(t);
    await t.pump(const Duration(seconds: WipeDialog.wait));
    await t.tap(find.text('지우기'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(calls.where((c) => c == 'wipeAnalysis').length, 1);
    expect(find.textContaining('분석 결과를 지웠어요'), findsOneWidget);
    expect(find.textContaining('지우는 중이에요'), findsNothing);
    expect(peopleVersion.value, pv + 1);
    expect(segmentsVersion.value, sv + 1);
    expect(recentVersion.value, rv + 1);
    expect(mergedPeople, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('지우기가 끝나면 떠 있는 검색 화면의 최근 검색어가 비어 보인다', (t) async {
    uiPrefs = {'recent': '인물A와 바다\n바다', 'accent': '2'};
    t.view.physicalSize = const Size(390, 1400) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SearchPage())));
    await t.pump();
    await t.pump();
    expect(find.text('최근 검색'), findsOneWidget);
    expect(find.text('인물A와 바다'), findsOneWidget);
    // Kotlin Wipe가 ui의 recent만 지웠다고 보고 판 번호를 올린다(wipeAnalysis가 하는 일)
    uiPrefs.remove('recent');
    recentVersion.value++;
    await t.pump();
    await t.pump();
    expect(find.text('최근 검색'), findsNothing);
    expect(find.text('인물A와 바다'), findsNothing);
    expect(uiPrefs['accent'], '2');
  });

  testWidgets('못 지우면 이유를 보인다', (t) async {
    wipeResult = {'ok': false, 'why': '정리를 멈추지 못했어요. 잠시 뒤 다시 해 주세요.'};
    await openSettings(t);
    final pv = peopleVersion.value;
    await openDialog(t);
    await t.pump(const Duration(seconds: WipeDialog.wait));
    await t.tap(find.text('지우기'));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('지우지 못했어요. 정리를 멈추지 못했어요'), findsOneWidget);
    expect(peopleVersion.value, pv);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('채널 오류도 이유로 보인다', (t) async {
    wipeResult = PlatformException(code: 'wipeAnalysis', message: 'SQLiteFullException');
    await openSettings(t);
    await openDialog(t);
    await t.pump(const Duration(seconds: WipeDialog.wait));
    await t.tap(find.text('지우기'));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('지우지 못했어요. SQLiteFullException'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('진단 화면은 지운 기록을 한 줄로 보인다', (t) async {
    runsDb = [
      {'mode': 'wipe', 'start': day, 'last': day, 'end': day, 'photos': 1234, 'faces': 56, 'vectors': 78,
        'rests': 0, 'max_temp': null, 'face_ms': null, 'vec_ms': null, 'stop': '완료', 'note': '분석 결과 지움'},
    ];
    t.view.physicalSize = const Size(390, 1400) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    await t.pump();
    await t.pump();
    expect(find.textContaining('분석 결과 지움'), findsOneWidget);
    expect(find.textContaining('사진 1,234장 · 얼굴 56개 · 장면 78장 분석을 지웠어요'), findsOneWidget);
    expect(find.textContaining('장당 얼굴'), findsNothing);
  });

  // #42 할 일 1: 진단 화면의 개발용 항목은 릴리스(kReleaseMode)에서 숨긴다. 정리 기록과 뺀 이미지는 남긴다
  for (final dev in [true, false]) {
    testWidgets('진단 화면 개발용 항목: ${dev ? '개발 빌드는 보인다' : '릴리스는 숨긴다'}', (t) async {
      runsDb = [
        {'mode': 'night', 'start': day, 'last': day, 'end': day, 'photos': 50, 'faces': 20, 'vectors': 50,
          'rests': 0, 'max_temp': 35.0, 'face_ms': 500.0, 'vec_ms': 9500.0, 'stop': '완료', 'note': ''},
      ];
      t.view.physicalSize = const Size(390, 1400) * 3;
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: DiagnosticsPage(dev: dev)));
      await t.pump();
      await t.pump();
      final m = dev ? findsOneWidget : findsNothing;
      expect(find.text('지금 정리 시작 (충전 없이)'), m);
      expect(find.text('멈춤'), m);
      expect(find.text('개발용'), m);
      expect(find.text('검색어 벡터 내보내기 (PC와 비교)'), m);
      expect(find.text('정리 기록'), findsOneWidget);
      expect(find.text('인물 찾기에서 뺀 이미지'), findsOneWidget);
      expect(find.textContaining('장당 얼굴 0.5초 · 장면 9.5초'), findsOneWidget);
    });
  }

  test('진단 화면은 기본으로 릴리스가 아니면 개발용 항목을 보인다', () {
    expect(const DiagnosticsPage().dev, isTrue); // 시험은 디버그로 돈다
  });
}
