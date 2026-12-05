// #44: 남은 밤 추정 — 기다린 시간을 뺀 정리 속도(장당 얼굴·장면 시간) × 하룻밤 작업 시간(240분).
// 몇 장만 하고 끝난 조각이나 오래 기다린 조각이 속도를 낮추지 않는다. 폰 없이 순수 함수로 본다.
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_tracer/main.dart';

final t0 = DateTime(2026, 12, 4, 23).millisecondsSinceEpoch;

/// 정리 기록 한 줄. wait: 시작~마지막 사이 기다린 분
Map<String, dynamic> run(String mode, int photos, int vectors, {double? faceMs, double? vecMs, int waitMin = 0, int rests = 0}) {
  final work = photos * (faceMs ?? 0) + vectors * (vecMs ?? 0);
  final last = t0 + work.round() + waitMin * 60000;
  return {'mode': mode, 'start': t0, 'last': last, 'end': last, 'photos': photos, 'faces': 0, 'vectors': vectors,
    'face_ms': faceMs, 'vec_ms': vecMs, 'rests': rests, 'max_temp': 30.0, 'stop': '완료', 'note': ''};
}

void main() {
  test('하룻밤 작업 시간은 충전 6시간 × 10/15 = 240분, 실측 보정 0.7', () {
    expect(nightWorkMinutes, 240);
    expect(workOverhead, 0.7);
  });

  test('(a) 몇 장짜리 밤 기록만 있어도 장당 시간으로 계산해 399장(약 800단위)이 하룻밤이 된다', () {
    // S8 첫 조각: 화면이 켜져 9분을 '사용 중'으로 기다리고 3장만 했다. 장당 얼굴 0.5초·장면 9.5초
    final runs = [run('night', 3, 3, faceMs: 500, vecMs: 9500, waitMin: 9)];
    // 일한 시간 = 3×0.5 + 3×9.5 = 30초, 6단위 → 분당 12단위 → 하룻밤 12 × 0.7(실측 보정) × 240 = 2,016단위
    expect(workRate(runs), closeTo(12, 1e-9));
    expect(nightCapacity(runs), 2016);
    expect(nightsFor(runs, 399 + 399), 1);
  });

  test('(b) 기다린 시간이 길어도 속도가 떨어지지 않는다', () {
    final quick = [run('night', 50, 50, faceMs: 500, vecMs: 10000)];
    final waited = [run('night', 50, 50, faceMs: 500, vecMs: 10000, waitMin: 120, rests: 5)];
    expect(workRate(waited), workRate(quick));
    expect(nightCapacity(waited), nightCapacity(quick));
  });

  test('(c) 처리한 일이 있는 night·now 기록이 없으면 null', () {
    expect(workRate([]), isNull);
    expect(nightsFor([], 800), isNull);
    // 일이 없던 조각, 지운 기록(wipe), 장당 시간이 없는 기록은 세지 않는다
    final none = [
      run('night', 0, 0, waitMin: 10),
      run('wipe', 1234, 78),
      run('night', 5, 0),
    ];
    expect(workRate(none), isNull);
    expect(nightsFor(none, 800), isNull);
  });

  test('여러 기록은 단위 합 / 일한 시간 합, 남은 일이 많으면 올림', () {
    final runs = [
      run('night', 3, 3, faceMs: 500, vecMs: 9500, waitMin: 9),
      run('now', 57, 57, faceMs: 500, vecMs: 10000),
    ];
    // 단위 120, 일한 시간 30초 + 57×10.5초 = 628.5초 → 분당 약 11.46 → 하룻밤 11.46 × 0.7 × 240 ≈ 1,924
    expect(nightCapacity(runs), 1924);
    expect(nightsFor(runs, 1924), 1);
    expect(nightsFor(runs, 1925), 2);
    expect(nightsFor(runs, 0), 1); // 남은 일이 없어도 1(오늘 밤이면 끝나요)
  });
}
