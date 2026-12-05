part of '../main.dart';

// ───────────────────────────── 화면 설정: 대표 색 · 화면 모드

/// 사용자가 고른 대표 색과 화면 모드. 설정에서 바꾸면 앱 전체가 다시 그려진다
class Look {
  const Look(this.accentIndex, this.mode);
  final int accentIndex;
  final ThemeMode mode;
  Color get accent => accents[accentIndex].$1;

  /// 고를 수 있는 대표 색 — 흰 글자를 올려도 읽히는 진하기(대비 4.5:1 이상)
  static const accents = <(Color, String)>[
    (Color(0xFF2563EB), '파랑'),
    (Color(0xFF0F766E), '청록'),
    (Color(0xFFC2410C), '주황'),
    (Color(0xFF6D28D9), '보라'),
    (Color(0xFFBE185D), '분홍'),
    (Color(0xFF334155), '먹색'),
  ];
  static const modes = {'system': ThemeMode.system, 'light': ThemeMode.light, 'dark': ThemeMode.dark};

  static final current = ValueNotifier(const Look(0, ThemeMode.system));

  static Future<void> load() async {
    try {
      final a = int.tryParse(await pref('accent') ?? '') ?? 0;
      final m = modes[await pref('mode')] ?? ThemeMode.system;
      current.value = Look(a.clamp(0, accents.length - 1), m);
    } catch (_) {} // 채널이 아직 없으면(테스트) 기본값
  }

  static Future<void> set({int? accent, ThemeMode? mode}) async {
    final v = Look(accent ?? current.value.accentIndex, mode ?? current.value.mode);
    current.value = v;
    await setPref('accent', '${v.accentIndex}');
    await setPref('mode', modes.entries.firstWhere((e) => e.value == v.mode).key);
  }
}

/// 사진 크게 보기의 얼굴 상자 보기/숨기기. 앱 전체에서 하나, 다시 켜도 그대로(#11)
class ShowFaces {
  static final on = ValueNotifier(true);

  static Future<void> load() async {
    try {
      on.value = await pref('faces') != '0';
    } catch (_) {} // 채널이 아직 없으면(테스트) 기본값
  }

  static Future<void> set(bool v) async {
    on.value = v;
    await setPref('faces', v ? '1' : '0');
  }
}

/// 흰(어두운) 바탕에 대표 색 하나만 쓰는 깔끔한 테마. 카드는 그림자 없이 옅은 테두리
ThemeData buildTheme(Color accent, Brightness b) {
  final dark = b == Brightness.dark;
  var cs = ColorScheme.fromSeed(seedColor: accent, brightness: b);
  if (!dark) cs = cs.copyWith(primary: accent, onPrimary: Colors.white);
  final bg = dark ? const Color(0xFF111214) : const Color(0xFFF7F8FA);
  final card = dark ? const Color(0xFF1C1D20) : Colors.white;
  final line = dark ? const Color(0xFF2C2D31) : const Color(0xFFEEF0F3);
  final base = ThemeData(useMaterial3: true, colorScheme: cs, brightness: b);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    dividerColor: line,
    textTheme: base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: card,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: line)),
    ),
    appBarTheme: AppBarTheme(backgroundColor: bg, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: cs.primary.withValues(alpha: 0.14),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? cs.primary : cs.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w400,
          color: s.contains(WidgetState.selected) ? cs.primary : cs.onSurfaceVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          // 버튼 글자는 테마 글꼴을 물려받게 기본 글자 모양에서 고친다 (새 TextStyle은 글꼴이 빠진다)
          textStyle: base.textTheme.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: base.textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
    ),
    chipTheme: base.chipTheme.copyWith(shape: const StadiumBorder(), side: BorderSide(color: line)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent, showDragHandle: true),
    dialogTheme: DialogThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
  );
}

/// 화면 설정 한 줄(문자열). Kotlin SharedPreferences "ui"에 둔다
Future<String?> pref(String key) => channel.invokeMethod<String>('pref', {'key': key});
Future<void> setPref(String key, String? value) => channel.invokeMethod('setPref', {'key': key, 'value': value});

// ───────────────────────────── 정리 상태: 탭 어디서나 같은 값을 본다

/// 지금 정리 상태(Kotlin status). 앱이 떠 있는 동안 3초마다 읽는다
class Status extends ChangeNotifier {
  Status._();
  static final i = Status._();

  Map<String, dynamic>? s;
  List<Map<String, dynamic>> runs = [];
  String? error;
  Timer? _timer;
  int _tick = 0;

  void start() {
    refresh(scan: true);
    _timer ??= Timer.periodic(const Duration(seconds: 3), (_) => refresh());
  }

  /// 테스트에서 화면을 닫을 때
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  // 스캔은 WorkManager 작업으로 맡기고(포그라운드 서비스·알림 없음, #45), 화면은 진행만 읽어 온다
  Future<void> refresh({bool scan = false}) async {
    try {
      if (scan) await channel.invokeMethod('scan');
      s = Map<String, dynamic>.from(await channel.invokeMethod('status'));
      _checkPeopleGen();
      _checkSegmentsGen();
      final flipped = _checkRunning();
      if (scan || flipped || _tick++ % 20 == 0) {
        runs = ((await channel.invokeMethod('runs')) as List).map((e) => Map<String, dynamic>.from(e)).toList();
        _checkRuns();
      }
      error = null;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  int? _peopleGen; // 처음 읽은 값은 기준으로만 둔다

  /// 다시 묶기·밤 정리·지금 정리 끝(#29 D·E): 화면 밖에서 묶음·인물 지정이 바뀌면 Kotlin이 people_gen을 올린다.
  /// 바뀐 것을 보면 peopleVersion을 올려 인물 탭·홈·검색이 다시 읽게 한다
  void _checkPeopleGen() {
    final g = (s?['people_gen'] as num?)?.toInt();
    if (g == null) return;
    if (_peopleGen != null && g != _peopleGen) peopleVersion.value++;
    _peopleGen = g;
  }

  int? _segmentsGen; // 처음 읽은 값은 기준으로만 둔다

  /// 스캔이 구간(순간의 번호·장 수·표지)을 바꾸면(#31) Kotlin이 segments_gen을 올린다. 바뀐 것을 보면 segmentsVersion을 올린다
  void _checkSegmentsGen() {
    final g = (s?['segments_gen'] as num?)?.toInt();
    if (g == null) return;
    if (_segmentsGen != null && g != _segmentsGen) segmentsVersion.value++;
    _segmentsGen = g;
  }

  bool? _running; // 처음 읽은 값은 기준으로만 둔다

  /// 정리가 시작되거나 끝난 틱(#36): 1분(20틱)을 기다리지 않고 그 자리에서 runs를 다시 읽게 한다
  bool _checkRunning() {
    final r = s?['running'] == true;
    final flipped = _running != null && r != _running;
    _running = r;
    return flipped;
  }

  String? _runsKey; // 처음 읽은 값은 기준으로만 둔다
  int _runsGen = 0;

  /// 다시 읽은 정리 기록이 달라졌을 때마다 오른다(#36). 진단 화면이 이걸 보고 기록을 다시 읽는다
  int get runsGen => _runsGen;

  void _checkRuns() {
    final f = runs.isEmpty ? null : runs.first;
    final k = '${runs.length}|${f?['start']}|${f?['end']}|${f?['stop']}|${f?['last']}|${f?['photos']}';
    if (_runsKey != null && k != _runsKey) _runsGen++;
    _runsKey = k;
  }

  /// 테스트용: 싱글턴에 남은 기준값을 지운다
  @visibleForTesting
  void resetForTest() {
    stop();
    s = null;
    runs = [];
    error = null;
    _tick = 0;
    _running = null;
    _runsKey = null;
  }

  int _n(String k) => (s?[k] as num?)?.toInt() ?? 0;
  bool get ready => s != null;
  bool get permission => s?['photos_permission'] == true;
  bool get batteryOk => s?['battery_exempt'] == true;
  bool get running => s?['running'] == true;
  bool get nightOn => s?['night_on'] == true;
  bool get scanning => s?['scan_phase'] != null;

  /// 갤러리 목록 읽기(Scanner.phase): '읽기'(한 장씩 목록을 본다) → '구간'(찍은 날짜·장소로 순간을 나눈다). 안 돌면 null
  String? get scanPhase => s?['scan_phase'] as String?;
  int get scanDone => _n('scan_done');
  int get scanTotal => _n('scan_total');

  /// 목록 읽기 막대 비율. 전체 장 수를 알고 '읽기' 단계일 때만, 아니면 null(움직이는 막대)
  double? get scanProgress =>
      scanPhase == '읽기' && scanTotal > 0 ? (scanDone / scanTotal).clamp(0.0, 1.0) : null;

  /// 목록 읽기 한 줄: "사진 목록을 읽고 있어요 · 3,200 / 10,527장" / 순간 나누기 단계 / 전체를 아직 모르면 숫자 없이
  String get scanTitle {
    if (scanPhase == '구간') return '찍은 날짜와 장소로 순간을 나누고 있어요';
    if (scanTotal > 0) return '사진 목록을 읽고 있어요 · ${fmtInt(scanDone.clamp(0, scanTotal))} / ${fmtInt(scanTotal)}장';
    return '사진 목록을 읽고 있어요';
  }
  String? get restWhy => s?['rest_why'] as String?;
  int get restLeftMin => _n('rest_left') ~/ 60 + 1;
  int get photos => _n('photos');
  int get segments => _n('segments');
  bool get _reface => _n('reface_done') < _n('reface_needed');

  /// 해야 할 일 전체(얼굴 확인 + 장면 분석 + 얼굴 다시 분석)와 끝낸 일
  int get total => photos - _n('failed') + _n('vec_needed') + (_reface ? _n('reface_needed') : 0);
  int get done => _n('faces_done') + _n('vec_done') + (_reface ? _n('reface_done') : 0);
  double get progress => total == 0 ? 0 : (done / total).clamp(0.0, 1.0);
  bool get allDone => ready && total > 0 && done >= total && !scanning;

  /// 아직 아무것도 정리하지 않음(첫날)
  bool get untouched => ready && _n('faces_done') == 0 && _n('vec_done') == 0;

  /// 하룻밤 처리 능력(사진+장면 단위). 기록이 없으면 null
  int? get perNight => nightCapacity(runs);

  /// 남은 밤 수. 처리량을 아직 모르면 null
  int? get nightsLeft => nightsFor(runs, total - done);
}

// ───────────────────────────── 남은 밤 추정 (#44)

/// 하룻밤에 정리하는 데 쓴다고 보는 시간(분): 충전 6시간 × 10/15 = 240분.
/// 밤 정리는 15분 주기로 깨어나 시스템이 멈추는 약 10분까지 돈다(IndexWorker: 주기 15분, NIGHT_SLICE_END)
const nightWorkMinutes = 6 * 60 * 10 ~/ 15;

/// 정리에 실제로 쓴 시간 1분당 처리량(사진+장면 단위). 처리한 일이 있는 night·now 기록이 없으면 null.
/// 기록마다 장당 얼굴·장면 시간(face_ms·vec_ms, 중앙값)으로 일한 시간 = 사진 × 얼굴 + 장면 × 장면 시간을 잡는다 —
/// 시작~끝 시각을 쓰면 기다린 시간(폰 사용 중 대기, 식히기 쉼)이 섞여, 몇 장 하고 끝난 조각이 속도를 크게 낮춘다.
/// 최근 10개를 모아 (단위 합) / (일한 시간 합)
double? workRate(List<Map<String, dynamic>> runs) {
  var units = 0.0, ms = 0.0;
  var n = 0;
  for (final r in runs) {
    if (n >= 10) break;
    if (r['mode'] != 'night' && r['mode'] != 'now') continue;
    final p = (r['photos'] as num? ?? 0).toDouble(), v = (r['vectors'] as num? ?? 0).toDouble();
    final t = p * (r['face_ms'] as num? ?? 0) + v * (r['vec_ms'] as num? ?? 0);
    if (p + v <= 0 || t <= 0) continue; // 처리한 일이 없거나 장당 시간이 없는 기록
    units += p + v;
    ms += t;
    n++;
  }
  return n == 0 ? null : units / (ms / 60000);
}

/// 장당 시간 합으로 잰 속도에 곱하는 실측 보정: 디코드·DB 쓰기·조각 시작 모델 로딩 등 재지 않는 시간.
/// S8 12-04 정상 조각 9개(약 82분)에서 약 791단위 → 분당 8.5~9.6단위, 장당 시간 이론값은 분당 약 11.4 → 0.7~0.8배
const workOverhead = 0.7;

/// 하룻밤 능력 = 속도 × [workOverhead] × [nightWorkMinutes]
int? nightCapacity(List<Map<String, dynamic>> runs) {
  final r = workRate(runs);
  // 0.7의 부동소수 오차로 2016이 2015.999…가 되지 않게 아주 작은 값을 더해 내린다
  return r == null ? null : (r * workOverhead * nightWorkMinutes + 1e-9).floor();
}

/// 남은 일(단위)에 드는 밤 수(올림, 1~999). 속도를 아직 모르면 null
int? nightsFor(List<Map<String, dynamic>> runs, int left) {
  final c = nightCapacity(runs);
  if (c == null || c <= 0) return null;
  return (left / c).ceil().clamp(1, 999);
}

// ───────────────────────────── 글자 모양

String fmtDate(int? ms, {bool time = false}) {
  if (ms == null) return '날짜 모름';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  final day = '${d.year}.${two(d.month)}.${two(d.day)}';
  return time ? '$day ${two(d.hour)}:${two(d.minute)}' : day;
}

/// "2026년 10월 12일", 올해면 "10월 12일"
String fmtDay(int ms, {bool year = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return year || d.year != DateTime.now().year ? '${d.year}년 ${d.month}월 ${d.day}일' : '${d.month}월 ${d.day}일';
}

/// 순간의 날짜: 하루면 "10월 12일", 여러 날이면 "10월 12일 – 13일" / "10월 30일 – 11월 2일"
String fmtRange(int start, int end) {
  final a = DateTime.fromMillisecondsSinceEpoch(start), b = DateTime.fromMillisecondsSinceEpoch(end);
  final head = fmtDay(start);
  if (a.year == b.year && a.month == b.month && a.day == b.day) return head;
  if (a.year == b.year && a.month == b.month) return '$head – ${b.day}일';
  if (a.year == b.year) return '$head – ${b.month}월 ${b.day}일';
  return '$head – ${fmtDay(end, year: true)}';
}

String fmtTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final pm = d.hour >= 12;
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${pm ? '오후' : '오전'} $h:${d.minute.toString().padLeft(2, '0')}';
}

/// "엄마와" / "아들과": 마지막 글자에 받침이 있으면 '과'
String withWa(String s) {
  final c = s.isEmpty ? 0 : s.runes.last;
  final batchim = c >= 0xAC00 && c <= 0xD7A3 && (c - 0xAC00) % 28 != 0;
  return '$s${batchim ? '과' : '와'}';
}

String fmtInt(num v) => v.toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// 화면에 쓸 인물 이름: "이름(관계)" — 이름과 관계가 같으면 하나만
String personLabel(Map<String, dynamic> p) {
  final r = p['relation'] as String?;
  return r == null || r == p['name'] ? p['name'] as String : '${p['name']}($r)';
}

/// 등록한 인물 목록 (id, name, relation, birth_year, n, refs, face)
Future<List<Map<String, dynamic>>> loadPeople() async =>
    ((await channel.invokeMethod('people')) as List).map((e) => Map<String, dynamic>.from(e)).toList();

/// 인물 목록 판 번호(#27). 인물을 등록·고치기·합치기·지우기·맞다/아니다 하면 올린다.
/// 탭은 IndexedStack이라 한 번 만든 화면(인물 탭·홈·검색)이 그대로 남아, 알리지 않으면 다른 곳에서 바꾼 것을 모른다
final peopleVersion = ValueNotifier<int>(0);

/// 순간(구간)을 여는 채널 인자(#32): 번호 id는 스캔마다 다시 매겨지므로, Kotlin(Moments.resolve)이
/// 표지 사진 photo가 든 구간 → start~end와 겹치는 구간 → id 순으로 지금 구간을 찾는다
Map<String, Object?> momentKey(Object? id, Object? photo, Object? start, Object? end) =>
    {'id': id, 'photo': photo, 'start': start, 'end': end};

/// 구간 판 번호(#31): 스캔이 순간(구간)을 다시 만들어 바뀌면 Status가 올린다. 홈 순간·순간 사진 목록이 다시 읽는다
final segmentsVersion = ValueNotifier<int>(0);

/// 최근 검색어 판 번호(#42 후속): 분석 결과 지우기가 최근 검색어(ui prefs 'recent')를 지우면 올린다. 검색 화면이 다시 읽는다
final recentVersion = ValueNotifier<int>(0);

/// 합친 인물의 대응(#34): 옛 id → 남은 id. Kotlin Who.merge는 ids의 첫 인물로 모으고 나머지를 지운다.
/// changePeople('whoMerge')가 성공하면 채운다. 검색에서 고른 인물을 남은 인물로 바꿀 때 쓴다(앱을 끄면 비워진다)
final mergedPeople = <int, int>{};

/// 합쳐진 인물이면 남은 인물 id로(여러 번 합쳤으면 끝까지 따라간다), 아니면 그대로
int mergedId(int id) {
  var x = id;
  for (var i = 0; i < 32; i++) {
    final n = mergedPeople[x];
    if (n == null || n == x) break;
    x = n;
  }
  return x;
}

/// 인물을 바꾸는 채널 호출(who*). 끝나면 성공·실패와 상관없이 peopleVersion을 올린다(실패해도 일부는 바뀌었을 수 있다)
Future<T?> changePeople<T>(String method, Map<String, Object?> args) async {
  try {
    final r = await channel.invokeMethod<T>(method, args);
    if (method == 'whoMerge') {
      final ids = [for (final e in (args['ids'] as List? ?? const [])) (e as num).toInt()];
      for (final o in ids.skip(1)) {
        if (o != ids.first) mergedPeople[o] = ids.first;
      }
    }
    return r;
  } finally {
    peopleVersion.value++;
  }
}

/// peopleVersion을 듣는 쪽이 다시 읽기를 잠깐 모은다(#29). '이 사람 맞나요?'에서 빠르게 답하면 판 번호가 줄줄이 올라
/// 인물 탭·홈·검색이 매번 다시 읽으면 같은 작업 줄(worker)이 막혀 다음 묶음 로딩이 늦다
const peopleSettle = Duration(milliseconds: 300);

/// 마지막 부름 뒤 [delay] 동안 조용하면 [fn]을 한 번 부른다. 화면 dispose 때 cancel
class Debounced {
  Debounced(this.fn, [this.delay = peopleSettle]);
  final VoidCallback fn;
  final Duration delay;
  Timer? _t;

  void call() {
    _t?.cancel();
    _t = Timer(delay, fn);
  }

  bool get pending => _t?.isActive ?? false;

  void cancel() {
    _t?.cancel();
    _t = null;
  }
}

// ───────────────────────────── 공용 위젯

/// 화면 제목: 큰 글씨 한 줄 + 오른쪽 버튼
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.headlineSmall)),
          ?trailing,
        ]),
      );
}

/// 묶음 제목 (작은 굵은 글씨)
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          ?trailing,
        ]),
      );
}

/// 둥근 원 안의 얼굴. 얼굴이 없으면 이름 첫 글자
class FaceAvatar extends StatelessWidget {
  const FaceAvatar({super.key, this.face, this.label = '', this.size = 56});
  final int? face;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: face == null
            ? Container(
                color: cs.secondaryContainer,
                alignment: Alignment.center,
                child: label.isEmpty
                    ? Icon(Icons.person_outline, size: size * 0.45, color: cs.onSecondaryContainer)
                    : Text(label.characters.first, style: TextStyle(fontSize: size * 0.36, color: cs.onSecondaryContainer)),
              )
            : Thumb(face!, face: true, size: size > 90 ? 320 : 256), // 크게 보이는 얼굴은 더 크게 잘라 온다
      ),
    );
  }
}

/// 진행 막대 (둥근 끝)
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.height = 6});
  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: LinearProgressIndicator(
            value: value, minHeight: height, backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest),
      );
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = '확인', bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error, minimumSize: const Size(0, 44)) : FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(context, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ??
    false;

/// 인물 정보: 이름(또는 호칭, 필수)·관계·생년. 돌려주는 맵은 채널에 그대로 넘긴다
Future<Map<String, dynamic>?> askPerson(BuildContext context, String title, [Map<String, dynamic>? cur]) {
  final name = TextEditingController(text: cur?['name'] as String? ?? '');
  final relation = TextEditingController(text: cur?['relation'] as String? ?? '');
  final birth = TextEditingController(text: cur?['birth_year']?.toString() ?? '');
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (context) => AlertDialog(
      // 작은 화면(S8)에서 키보드가 올라오면 입력칸 세 줄이 넘친다(#27) — 내용을 스크롤되게
      scrollable: true,
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: '이름 또는 호칭', hintText: '예: 지우, 엄마')),
        TextField(controller: relation, decoration: const InputDecoration(labelText: '나와의 관계 (선택)', hintText: '예: 딸, 아내, 조카 — 검색에 써요')),
        TextField(controller: birth, keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '태어난 해 (선택)', hintText: '예: 2022 — 사진마다 그때 나이를 보여 줘요')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () {
            if (name.text.trim().isEmpty) return;
            final y = int.tryParse(birth.text.trim());
            Navigator.pop(context, {
              'name': name.text.trim(),
              'relation': relation.text.trim().isEmpty ? null : relation.text.trim(),
              'birth_year': y != null && y > 1900 && y <= DateTime.now().year ? y : null,
            });
          },
          child: const Text('확인'),
        ),
      ],
    ),
  );
}

/// 사진 목록 화면(순간·인물·자동 묶음). load가 {id, face} 목록을 주면(자동 묶음) 묶인 얼굴을 귀퉁이에 보인다
class PhotosPage extends StatefulWidget {
  const PhotosPage(
      {super.key, required this.title, required this.load, this.subtitle, this.subtitleOf, this.header, this.empty = emptyDefault});
  final String title;
  final String? subtitle;

  /// 장 수로 만드는 부제(읽기 전이면 null). subtitle보다 우선
  final String Function(int? n)? subtitleOf;
  final Widget? header;
  final Future<dynamic> Function() load;

  /// 사진이 0장일 때의 문구(#37). 순간을 여는 쪽은 [emptyMoment]를 준다
  final String empty;
  static const emptyDefault = '보여 줄 사진이 없어요';
  static const emptyMoment = '이 순간의 사진이 모두 지워졌어요';

  @override
  State<PhotosPage> createState() => _PhotosPageState();
}

class _PhotosPageState extends State<PhotosPage> {
  List<int>? ids;
  bool failed = false; // 목록을 못 읽음(#37): 스피너 대신 오류 문구 + 다시 시도. 전에 읽은 목록이 있으면 그것을 그대로 둔다
  final faces = <int, int>{}; // 사진 → 귀퉁이에 보일 얼굴
  int seq = 0; // 늦게 온 옛 목록이 덮지 않게
  int loadedVersion = -1; // 마지막으로 읽기 시작할 때의 peopleVersion
  int loadedSegments = -1; // 마지막으로 읽기 시작할 때의 segmentsVersion
  late final settle = Debounced(_load);

  @override
  void initState() {
    super.initState();
    // 뷰어에서 '아니에요'·이름 붙이기를 하면 이 목록(순간·인물 거르기)도 바뀐다(#29 B)
    peopleVersion.addListener(settle.call);
    // 보는 사이 스캔이 구간을 바꾸면 순간의 사진도 바뀐다(#31). load는 순간을 표지 사진으로 찾으니 다시 읽어도 같은 순간(#32)
    segmentsVersion.addListener(settle.call);
    _load();
  }

  @override
  void dispose() {
    peopleVersion.removeListener(settle.call);
    segmentsVersion.removeListener(settle.call);
    settle.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final s = ++seq;
    loadedVersion = peopleVersion.value;
    loadedSegments = segmentsVersion.value;
    try {
      final r = await widget.load();
      if (!mounted || s != seq) return;
      final f = <int, int>{};
      final list = (r as List).map((e) {
        if (e is Map) {
          final id = (e['id'] as num).toInt();
          if (e['face'] != null) f[id] = (e['face'] as num).toInt();
          return id;
        }
        return (e as num).toInt();
      }).toList();
      setState(() {
        ids = list;
        failed = false;
        faces
          ..clear()
          ..addAll(f);
      });
    } catch (e) {
      debugPrint('사진 목록 읽기 실패: $e');
      if (mounted && s == seq) setState(() => failed = true);
    }
  }

  /// 다시 시도: 오류 문구를 거두고 읽는 중으로
  void retry() {
    setState(() => failed = false);
    settle.cancel();
    _load();
  }

  /// 뷰어에서 돌아왔을 때 그사이 인물(또는 구간)이 바뀌었는데 아직 안 읽었으면 바로 읽는다
  Future<void> open(int i) async {
    await showPhoto(context, ids![i], ids: ids);
    if (mounted && (peopleVersion.value != loadedVersion || segmentsVersion.value != loadedSegments)) {
      settle.cancel();
      _load();
    }
  }

  Widget _message(BuildContext context, IconData icon, String text, {Widget? action}) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
          if (action != null) ...[const SizedBox(height: 16), action],
        ]),
      ),
    );
  }

  Widget _emptyView(BuildContext context) => _message(context, Icons.photo_library_outlined, widget.empty);

  Widget _failedView(BuildContext context) => _message(context, Icons.error_outline, '사진 목록을 읽지 못했어요',
      action: OutlinedButton.icon(onPressed: retry, icon: const Icon(Icons.refresh), label: const Text('다시 시도')));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title),
            if (widget.subtitleOf != null || widget.subtitle != null || ids != null)
              Text(widget.subtitleOf?.call(ids?.length) ?? widget.subtitle ?? '사진 ${fmtInt(ids!.length)}장',
                  style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
        body: ids == null
            ? (failed ? _failedView(context) : const Center(child: CircularProgressIndicator()))
            : CustomScrollView(slivers: [
                if (widget.header != null) SliverToBoxAdapter(child: widget.header),
                // 0장(#37): 순간의 사진을 갤러리에서 모두 지웠거나 거르기에 남은 사진이 없음
                if (ids!.isEmpty) SliverFillRemaining(hasScrollBody: false, child: _emptyView(context)),
                SliverPadding(
                  padding: const EdgeInsets.all(2),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 2, crossAxisSpacing: 2),
                    delegate: SliverChildBuilderDelegate(childCount: ids!.length, (context, i) {
                      final face = faces[ids![i]];
                      return GestureDetector(
                        onTap: () => open(i),
                        child: face == null
                            ? Thumb(ids![i])
                            : Stack(fit: StackFit.expand, children: [
                                Thumb(ids![i]),
                                Align(
                                  alignment: Alignment.bottomRight,
                                  child: FractionallySizedBox(
                                    widthFactor: 0.42,
                                    heightFactor: 0.42,
                                    child: Container(
                                      margin: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                                      child: ClipOval(child: Thumb(face, face: true)),
                                    ),
                                  ),
                                ),
                              ]),
                      );
                    }),
                  ),
                ),
              ]),
      );
}

/// 썸네일은 Kotlin이 MediaStore에서 만들어 JPEG로 준다. 최근 것만 메모리에 둔다.
/// 사진 썸네일은 칸의 실제 픽셀 크기(칸 긴 변 × 화면 밀도)에 맞는 단계로 요청한다 — `size`는 최소값.
/// 얼굴 조각(`face: true`)은 `size` 그대로.
class Thumb extends StatelessWidget {
  const Thumb(this.id, {super.key, this.size = 256, this.face = false, this.fit = BoxFit.cover});
  final int id;
  final int size;
  final bool face;
  final BoxFit fit;

  /// 요청 크기 단계: 캐시 키가 흩어지지 않게 몇 가지로만 묶는다
  static const steps = [256, 384, 512, 768, 1024];

  /// 캐시 상한: JPEG 바이트 합계와 개수 (큰 썸네일이 늘어도 메모리가 과하지 않게)
  static const _maxBytes = 60 << 20;
  static const _maxCount = 400;

  static final _cache = <String, Future<Uint8List?>>{};
  static final _bytesOf = <String, int>{}; // 받은 썸네일의 바이트 수 (다 받은 것만)
  static int _total = 0;

  /// 칸에 필요한 픽셀(px) 이상인 가장 작은 단계. min보다 작게는 고르지 않는다
  static int pick(double px, int min) {
    for (final s in steps) {
      if (s >= px && s >= min) return s;
    }
    return min > steps.last ? min : steps.last;
  }

  static void _trim() {
    while ((_total > _maxBytes || _cache.length > _maxCount) && _cache.length > 1) {
      final k = _cache.keys.first; // 맨 앞 = 가장 오래 안 쓴 것
      _cache.remove(k);
      _total -= _bytesOf.remove(k) ?? 0;
    }
  }
  static final _big = <int, Future<Uint8List?>>{}; // 크게 보기용 원본 축소본: 커서 몇 장만 둔다

  /// 크게 보기용: 원본을 긴 변 1600px로 줄인 것 (썸네일은 크게 늘리면 뭉개진다).
  /// null이면 지운 사진(#37: Kotlin이 파일 없음을 null로 준다), 오류면 읽을 수 없는 사진
  static Future<Uint8List?> full(int id) {
    final f = _big.remove(id) ?? channel.invokeMethod<Uint8List>('photo', {'id': id, 'max': 1600}).catchError((_) => bytes(id, 1024));
    _big[id] = f;
    if (_big.length > 8) _big.remove(_big.keys.first);
    return f;
  }

  static Future<Uint8List?> bytes(int id, int size, {bool face = false}) {
    final key = '$face/$id/$size';
    final hit = _cache.remove(key);
    final f = hit ?? (face
        ? channel.invokeMethod<Uint8List>('faceThumb', {'id': id, 'size': size == 256 ? 160 : size})
        : channel.invokeMethod<Uint8List>('thumb', {'id': id, 'size': size}));
    _cache[key] = f; // 맨 뒤로 = 최근
    if (hit == null) {
      f.then((b) {
        // 다 받았을 때 아직 캐시에 있으면 바이트 수를 센다 (그 사이 밀려났으면 세지 않는다)
        if (b != null && identical(_cache[key], f) && !_bytesOf.containsKey(key)) {
          _bytesOf[key] = b.length;
          _total += b.length;
          _trim();
        }
      }, onError: (_) {});
    }
    _trim();
    return f;
  }

  Widget _image(BuildContext context, int s) => FutureBuilder<Uint8List?>(
        future: bytes(id, s, face: face),
        builder: (context, snap) {
          final cs = Theme.of(context).colorScheme;
          if (snap.data != null) {
            // 받은 그림이 이미 칸 픽셀에 맞으므로 cacheWidth로 줄여 풀 필요는 없다
            return Image.memory(snap.data!, fit: fit, gaplessPlayback: true);
          }
          // 읽는 중이면 빈 회색 칸, 못 읽었으면(지운 사진 null·오류, #37) 회색 칸에 작은 아이콘
          if (snap.connectionState != ConnectionState.done) return Container(color: cs.surfaceContainerHighest);
          return Container(
            key: const ValueKey('thumb-missing'),
            color: cs.surfaceContainerHighest,
            padding: const EdgeInsets.all(6),
            alignment: Alignment.center,
            child: FittedBox(child: Icon(Icons.image_not_supported_outlined, color: cs.onSurfaceVariant.withValues(alpha: 0.6))),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    if (face) return _image(context, size);
    return LayoutBuilder(builder: (context, box) {
      final w = box.hasBoundedWidth ? box.maxWidth : 0.0;
      final h = box.hasBoundedHeight ? box.maxHeight : 0.0;
      final side = w > h ? w : h;
      // 크기가 정해지지 않았으면(무한 제약) 지금 기본값 그대로
      if (side <= 0) return _image(context, size);
      final img = _image(context, pick(side * MediaQuery.devicePixelRatioOf(context), size));
      // 칸이 정해져 있으면 꽉 채운다: 제약이 느슨해도(Row 기본 center 등) 그림이 비율대로 줄어 빈 곳이 남지 않게
      return w > 0 && h > 0 ? SizedBox(width: w, height: h, child: img) : img;
    });
  }
}

/// 사진 위에 얼굴 상자. 얼굴 위치는 사진 대비 0~1이라, 디코드한 사진 비율대로 자리를 잡고 그 위에 그린다
class FacePhoto extends StatefulWidget {
  const FacePhoto(this.id,
      {super.key, this.faces = const [], this.names = const {}, this.who, this.onFace, this.showBoxes = true, this.zoom});
  final int id;
  final List<Map<String, dynamic>> faces;
  final Map<int, String> names;
  final int? who;
  final bool showBoxes;

  /// 이 사진을 감싼 InteractiveViewer의 배율(TransformationController). 주면 이름표 크기·상자 테두리 두께가
  /// 확대해도 화면에서 같게 보인다. 바뀔 때 상자·이름표 층만 다시 그린다(사진·페이지는 그대로)
  final ValueListenable<Matrix4>? zoom;
  final void Function(Map<String, dynamic> face)? onFace;

  @override
  State<FacePhoto> createState() => _FacePhotoState();
}

class _FacePhotoState extends State<FacePhoto> {
  late final Future<(Uint8List, ui.Image)?> image = _load();

  Future<(Uint8List, ui.Image)?> _load() async {
    final data = await Thumb.full(widget.id);
    return data == null ? null : (data, await decodeImageFromList(data));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: image,
        builder: (context, snap) {
          final r = snap.data;
          if (r == null) {
            // '읽는 중'과 '못 읽음'을 가른다(#37): 지운 사진(null)이나 읽기 오류에 스피너를 끝없이 돌리지 않는다. 상자·이름표도 없다
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()));
            }
            return _missing(context, snap.hasError ? '이 사진을 읽을 수 없어요' : '이 사진은 지워졌어요');
          }
          final (data, img) = r;
          return AspectRatio(
            aspectRatio: img.width / img.height,
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                onTapUp: (d) {
                  if (!widget.showBoxes) return;
                  final x = d.localPosition.dx / box.maxWidth, y = d.localPosition.dy / box.maxHeight;
                  // 상자 안을 누른 얼굴 중 가장 작은 것 (상자가 겹칠 때)
                  final hit = widget.faces.where((f) {
                    final fx = (f['x'] as num).toDouble(), fy = (f['y'] as num).toDouble();
                    final fw = (f['w'] as num).toDouble(), fh = (f['h'] as num).toDouble();
                    return x >= fx - 0.02 && x <= fx + fw + 0.02 && y >= fy - 0.02 && y <= fy + fh + 0.02;
                  }).toList()
                    ..sort((a, b) => ((a['w'] as num) * (a['h'] as num)).compareTo((b['w'] as num) * (b['h'] as num)));
                  if (hit.isNotEmpty) widget.onFace?.call(hit.first);
                },
                child: Stack(fit: StackFit.expand, children: [
                  Image.memory(data, fit: BoxFit.fill, gaplessPlayback: true),
                  if (widget.showBoxes)
                    Positioned.fill(
                      child: widget.zoom == null
                          ? _boxes(1)
                          : ValueListenableBuilder<Matrix4>(
                              valueListenable: widget.zoom!,
                              builder: (context, m, _) => _boxes(m.getMaxScaleOnAxis()),
                            ),
                    ),
                ]),
              ),
            ),
          );
        },
      );

  /// 사진을 못 읽었을 때의 빈 상태: 아이콘 + 한 줄. 뷰어에서는 이 페이지도 그대로 넘길 수 있다
  Widget _missing(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      key: const ValueKey('photo-missing'),
      height: 240,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.image_not_supported_outlined, size: 48, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(text, style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }

  /// 상자(그림)와 이름표(위젯) 층. s는 바깥 확대 배율 — 이름표는 1/s로 되돌려 화면 크기를 지킨다.
  /// 이름표는 누름을 받지 않아(IgnorePointer) 얼굴 탭 판정은 그대로 사진 좌표로 된다
  Widget _boxes(double s) {
    final labels = <Widget>[];
    for (final f in widget.faces) {
      final person = f['who'] as int?;
      final maybe = f['maybe'] as int?;
      final id = person ?? maybe;
      if (id == null || widget.names[id] == null) continue;
      final rel = Rect.fromLTWH(
          (f['x'] as num).toDouble(), (f['y'] as num).toDouble(), (f['w'] as num).toDouble(), (f['h'] as num).toDouble());
      labels.add(CustomSingleChildLayout(
        delegate: _LabelAt(rel, s),
        child: Transform.scale(
          scale: 1 / s,
          alignment: Alignment.topLeft,
          child: DecoratedBox(
            key: ValueKey('face-label-${f['id']}'),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text('${widget.names[id]}${maybe != null ? '?' : ''}',
                  maxLines: 1,
                  softWrap: false,
                  textScaler: TextScaler.noScaling, // 예전 그림 이름표처럼 사진을 덜 가리게 고정 크기
                  style: const TextStyle(color: Color(0xFF111827), fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ));
    }
    return Stack(fit: StackFit.expand, children: [
      CustomPaint(painter: _FaceBoxes(widget.faces, widget.who, s)),
      IgnorePointer(child: Stack(fit: StackFit.expand, children: labels)),
    ]);
  }
}

/// 이름표 자리: 얼굴 상자 바로 아래 가운데. 이름표는 1/s로 줄어 보이므로 화면 크기(child/s)로 사진 안에 맞춰 민다
class _LabelAt extends SingleChildLayoutDelegate {
  _LabelAt(this.rel, this.s);
  final Rect rel; // 사진 대비 0~1 얼굴 상자
  final double s;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final w = child.width / s, h = child.height / s;
    final cx = (rel.left + rel.width / 2) * size.width, bottom = rel.bottom * size.height;
    final x = (cx - w / 2).clamp(0.0, size.width > w ? size.width - w : 0.0);
    final y = (bottom + 4 / s).clamp(0.0, size.height > h ? size.height - h : 0.0);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_LabelAt old) => old.rel != rel || old.s != s;
}

/// 얼굴 상자: 둥근 흰 테두리(확대 배율 s로 나눠 화면에서 같은 두께). 이름표는 _FacePhotoState._boxes의 위젯
class _FaceBoxes extends CustomPainter {
  _FaceBoxes(this.faces, this.who, this.s);
  final List<Map<String, dynamic>> faces;
  final int? who;
  final double s;

  @override
  void paint(Canvas canvas, Size size) {
    for (final f in faces) {
      final person = f['who'] as int?;
      final maybe = f['maybe'] as int?;
      final mine = who != null && (person == who || maybe == who);
      final r = Rect.fromLTWH((f['x'] as num) * size.width, (f['y'] as num) * size.height,
          (f['w'] as num) * size.width, (f['h'] as num) * size.height);
      canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.18)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (mine ? 3 : 2) / s
            ..color = person != null || mine ? Colors.white : Colors.white60);
    }
  }

  @override
  bool shouldRepaint(_FaceBoxes old) => old.faces != faces || old.who != who || old.s != s;
}
