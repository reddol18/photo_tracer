// #33·#34: 검색 결과가 떠 있을 때 다른 곳(뷰어·인물 탭)에서 인물을 바꾸면(peopleVersion)
// #33 같은 검색을 조용히 다시(도는 표시 없이, 옛 결과를 둔 채, 스크롤 그대로),
// #34 고른 인물이 지워지면 칩에서 빼고, 합쳐지면 남은 인물로 바꾼다. #35 나이 기간과 겹쳐도 검색은 한 번.
// 채널은 목으로 둔다(폰 없이 PC에서). 이름은 일반 호칭만 쓴다.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_tracer/main.dart';

final day = DateTime(2026, 10, 12, 15, 24).millisecondsSinceEpoch;

Map<String, dynamic> person(int id, String name, {int? birth}) =>
    {'id': id, 'name': name, 'relation': null, 'birth_year': birth, 'n': 100 - id, 'refs': 1, 'face': null};

// 목 DB
late List<Map<String, dynamic>> stored; // 등록 인물
late Map<int, int> photoCount; // 인물 → 그 인물 사진 수(검색 결과 칸 수)
late List<Map<String, dynamic>> searchArgs; // 'search'로 받은 인자들
Completer<void>? hold; // 있으면 'search' 답을 이것이 끝날 때까지 미룬다(조용한 다시 검색 중의 화면 보기)

const josa = ['이랑', '과', '와', '의'];

/// Kotlin Search 흉내: 검색어 낱말 중 등록 이름(조사를 떼고)은 인물 낱말, 나머지는 장면. picks가 있고 모두 있는 인물이면 그것으로
Map<String, dynamic> fakeSearch(Map<String, dynamic> a) {
  final q = a['q'] as String;
  final picks = Map<String, dynamic>.from(a['picks'] as Map? ?? {});
  final ws = <Map<String, dynamic>>[];
  final rest = <String>[];
  for (final tok in q.split(' ').where((t) => t.isNotEmpty)) {
    final forms = [tok, for (final j in josa) if (tok.length > j.length && tok.endsWith(j)) tok.substring(0, tok.length - j.length)];
    Map<String, dynamic>? hit;
    String? word;
    for (final f in forms) {
      hit = stored.where((p) => (p['name'] as String).replaceAll(' ', '') == f).firstOrNull;
      if (hit != null) {
        word = f;
        break;
      }
    }
    if (hit == null) {
      rest.add(tok);
      continue;
    }
    final pick = (picks[word] as List?)?.map((e) => (e as num).toInt()).toList();
    final chosen = pick != null && pick.every((id) => stored.any((p) => p['id'] == id)) ? pick : [hit['id'] as int];
    ws.add({'word': word, 'chosen': chosen, 'cands': [{'ids': [hit['id']], 'note': ''}]});
  }
  final ids = {for (final w in ws) ...(w['chosen'] as List).cast<int>()};
  final n = ids.isEmpty ? 2 : ids.map((id) => photoCount[id] ?? 0).reduce((x, y) => x < y ? x : y);
  return {
    'items': [for (var i = 0; i < n; i++) {'kind': 'photo', 'cover': 1000 + i, 'date': day - i * 86400000}],
    'rest': rest.join(' '),
    'who': ws.isEmpty ? null : ws.map((w) => stored.firstWhere((p) => p['id'] == (w['chosen'] as List).first)['name']).join(' · '),
    'photos': n,
    'words': ws,
    'hint': false,
  };
}

Future<Object?> fake(MethodCall call) async {
  final a = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : <String, dynamic>{};
  switch (call.method) {
    case 'people':
      return [for (final p in stored) Map<String, dynamic>.from(p)];
    case 'search':
      searchArgs.add(a);
      final h = hold;
      if (h != null) await h.future;
      return fakeSearch(a);
    case 'whoDelete':
      stored.removeWhere((p) => p['id'] == a['id']);
      return null;
    case 'whoMerge':
      // Kotlin Who.merge: 첫 인물로 모으고 나머지는 지운다
      final ids = (a['ids'] as List).cast<int>();
      stored.removeWhere((p) => ids.skip(1).contains(p['id']));
      return null;
    case 'whoMark':
      return null;
    case 'yearCounts':
      return [{'year': 2025, 'n': 10}];
    case 'period':
      // 나이만(1살 하나): 생년 + 1년
      final y = (a['birth'] as int) + (a['a']['n'] as int);
      final f = DateTime(y).millisecondsSinceEpoch, to = DateTime(y + 1).millisecondsSinceEpoch - 1;
      return {'ranges': [[f, to]], 'from': f, 'to': to, 'range': '$y년', 'age': '1살'};
  }
  return null; // thumb 등: 그림 없음
}

Future<void> show(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(const MaterialApp(home: Scaffold(body: SearchPage())));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 100));
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> type(WidgetTester t, String q) async {
  await t.enterText(find.byType(TextField), q);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await settle(t);
}

Finder get spinner => find.byType(CircularProgressIndicator);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    stored = [person(1, '아빠'), person(3, '딸')];
    photoCount = {1: 20, 3: 20};
    searchArgs = [];
    hold = null;
    mergedPeople.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, fake);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('#33 인물 검색 결과가 떠 있을 때 인물이 바뀌면 조용히 다시 검색: 결과·장 수가 새로, 도는 표시 없이, 스크롤 그대로', (t) async {
    await show(t);
    await type(t, '딸 바다');
    expect(find.text('딸 사진 20장 · "바다" 잘 맞는 순'), findsOneWidget);
    final pos = t.state<ScrollableState>(find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first).position;
    await t.drag(find.byType(CustomScrollView), const Offset(0, -120));
    await t.pump();
    final scrolled = pos.pixels;
    expect(scrolled, greaterThan(0));
    final n = searchArgs.length;

    // 뷰어에서 "딸 아니에요"(whoMark) → 딸 사진이 하나 준다
    photoCount[3] = 19;
    hold = Completer<void>();
    await changePeople('whoMark', {'id': 3, 'faces': [1], 'ok': false});
    await t.pump(const Duration(milliseconds: 400)); // 디바운스가 지나 다시 검색을 보냈다(답은 아직)
    await t.pump();
    expect(searchArgs.length, n + 1);
    expect(searchArgs.last['q'], '딸 바다');
    expect(find.text('딸 사진 20장 · "바다" 잘 맞는 순'), findsOneWidget); // 답이 오기 전에는 옛 결과 그대로
    expect(spinner, findsNothing); // 로딩 표시 없음
    hold!.complete();
    hold = null;
    await settle(t);
    expect(find.text('딸 사진 19장 · "바다" 잘 맞는 순'), findsOneWidget);
    expect(spinner, findsNothing);
    expect(pos.pixels, scrolled); // 스크롤 위치 그대로
    expect(searchArgs.length, n + 1); // 한 번만
  });

  testWidgets('#33 장면만 찾은 결과는 인물이 바뀌어도 다시 검색하지 않는다', (t) async {
    await show(t);
    await type(t, '바다');
    final n = searchArgs.length;
    await changePeople('whoMark', {'id': 3, 'faces': [1], 'ok': false});
    await settle(t);
    expect(searchArgs.length, n);
  });

  testWidgets('#34 고른 인물을 지우면 칩에서 빠지고 나머지 검색은 그대로', (t) async {
    await show(t);
    await type(t, '아빠 딸 바다');
    expect(find.byTooltip('딸 빼기'), findsOneWidget);
    expect(find.byTooltip('아빠 빼기'), findsOneWidget);
    final n = searchArgs.length;
    await changePeople('whoDelete', {'id': 3});
    await settle(t);
    expect(find.byTooltip('딸 빼기'), findsNothing);
    expect(find.byTooltip('아빠 빼기'), findsOneWidget);
    expect(find.text('?'), findsNothing);
    expect(searchArgs.length, n + 1);
    expect(searchArgs.last['q'], '아빠 바다');
    expect(find.text('아빠 사진 20장 · "바다" 잘 맞는 순'), findsOneWidget);
  });

  testWidgets('#34 검색어의 인물이 다 지워져 남는 말이 없으면 처음 화면', (t) async {
    await show(t);
    await type(t, '딸');
    expect(find.byTooltip('딸 빼기'), findsOneWidget);
    final n = searchArgs.length;
    await changePeople('whoDelete', {'id': 3});
    await settle(t);
    expect(searchArgs.length, n); // 다시 검색하지 않고
    expect(find.text('이렇게 찾아보세요'), findsOneWidget); // 처음 화면
  });

  testWidgets('#34 고른 인물이 합쳐지면 남은 인물 이름으로, 다시 검색 picks에 남은 id', (t) async {
    stored = [person(1, '아빠'), person(3, '딸'), person(5, '인물A')];
    photoCount[5] = 7;
    await show(t);
    await type(t, '인물A과 바다');
    expect(find.byTooltip('인물A 빼기'), findsOneWidget);
    final n = searchArgs.length;
    await changePeople('whoMerge', {'ids': [3, 5]}); // 인물A를 딸로 합친다(딸이 남는다)
    expect(mergedPeople, {5: 3});
    await settle(t);
    expect(find.byTooltip('인물A 빼기'), findsNothing);
    expect(find.byTooltip('딸 빼기'), findsOneWidget);
    expect(find.text('?'), findsNothing);
    expect(searchArgs.length, n + 1);
    expect(searchArgs.last['q'], '딸과 바다'); // 낱말을 남은 인물 이름으로(조사는 그대로)
    expect((searchArgs.last['picks'] as Map)['딸'], [3]);
    expect(find.text('딸 사진 20장 · "바다" 잘 맞는 순'), findsOneWidget);
  });

  testWidgets('#35와 겹침: 나이 기간의 생년이 바뀐 인물 검색도 다시 검색은 한 번, 합친 인물의 나이 기간은 남은 인물로', (t) async {
    stored = [person(1, '아빠'), person(3, '딸', birth: 2018), person(5, '인물A', birth: 2020)];
    await show(t);
    await type(t, '아빠 바다');
    await t.tap(find.byKey(const ValueKey('add-period-chip')));
    await settle(t);
    await t.tap(find.descendant(of: find.byType(TabBar), matching: find.text('인물 나이')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('age-who-5')));
    await t.tap(find.byKey(const ValueKey('age-1살')));
    await settle(t);
    await t.tap(find.text('인물A 1살 보기'));
    await settle(t);
    expect(find.text('인물A 1살: 2021년'), findsOneWidget);
    expect(searchArgs.last['ranges'], [[DateTime(2021).millisecondsSinceEpoch, DateTime(2022).millisecondsSinceEpoch - 1]]);

    // 생년을 고치면(기간이 바뀜) + 인물 검색(#33) → 검색은 한 번
    var n = searchArgs.length;
    stored[2] = {...stored[2], 'birth_year': 2021};
    await changePeople('whoUpdate', {'id': 5, 'birth_year': 2021});
    await settle(t);
    expect(searchArgs.length, n + 1);
    expect(find.text('인물A 1살: 2022년'), findsOneWidget);

    // 인물A를 딸로 합치면 기간을 풀지 않고 딸의 나이로
    n = searchArgs.length;
    await changePeople('whoMerge', {'ids': [3, 5]});
    await settle(t);
    expect(searchArgs.length, n + 1);
    expect(find.text('딸 1살: 2019년'), findsOneWidget);
    expect(searchArgs.last['q'], '아빠 바다');
    expect(searchArgs.last['ranges'], [[DateTime(2019).millisecondsSinceEpoch, DateTime(2020).millisecondsSinceEpoch - 1]]);
  });
}
