part of '../main.dart';

// ───────────────────────────── 기간 거르기(#17): 홈·검색 결과가 함께 쓰는 '기간' 칩과 아래에서 올라오는 시트
// 날짜 계산은 하지 않는다. 고른 달·나이를 Kotlin "period"(When.sheet)에 보내 기간(from~to ms)과 표시 글을 받는다.
// 그래서 나이 → 기간은 검색어 "딸 3살 때"(#16 When.Age)와 같은 규칙 한곳에서 나온다.

/// 고른 기간. ranges(거르기 기간 목록 [[from, to], …] ms, 양 끝 포함 — 연도 여러 개면 여럿, #38),
/// from~to(전체를 덮는 처음·끝, 미리보기용), range("2023년", "2023.3~2023.8", "2025·2023·2020년"),
/// 나이로 골랐으면 who(인물 이름)·age("1~2살")
class PeriodPick {
  const PeriodPick({required this.ranges, required this.from, required this.to, required this.range, this.age, this.who, required this.sel});

  /// Kotlin "period"(When.sheet)의 답으로
  factory PeriodPick.of(Map<String, dynamic> r, {String? who, required Map<String, dynamic> sel}) {
    final from = (r['from'] as num).toInt(), to = (r['to'] as num).toInt();
    return PeriodPick(
      ranges: [for (final e in (r['ranges'] as List?) ?? [[from, to]]) [for (final v in e as List) (v as num).toInt()]],
      from: from,
      to: to,
      range: r['range'] as String,
      age: r['age'] as String?,
      who: who,
      sel: sel,
    );
  }

  final List<List<int>> ranges;
  final int from, to;
  final String range;
  final String? age, who;

  /// 시트를 다시 열 때 고른 것을 되살리기. kind years: years(고른 해 목록) / months: y1 m1 y2 m2(기간 탭) / age: person a b(인물 id, 나이 칩 순번)
  final Map<String, dynamic> sel;

  /// 칩 글: "2023년" / "2025·2023·2020년" / "2023.3~2023.8" / "딸 1~2살"
  String get label => age == null ? range : '${who ?? ''} $age'.trim();

  Map<String, Object> get args => {'ranges': ranges};

  /// 나이로 고른 기간인지(#35: 인물이 바뀌면 다시 계산한다)
  bool get byAge => sel['kind'] == 'age';

  /// 나이 기간의 주인(인물 id, #38). 나이 주인은 언제나 인물 조건도 된다(홈 인물 칩, 검색 search의 agePerson)
  int? get agePerson => byAge ? sel['person'] as int? : null;

  /// 거르는 기간이 같은지(글만 바뀌었으면 다시 읽지 않아도 된다)
  bool sameRanges(PeriodPick o) {
    if (ranges.length != o.ranges.length) return false;
    for (var i = 0; i < ranges.length; i++) {
      if (ranges[i].length != o.ranges[i].length) return false;
      for (var k = 0; k < ranges[i].length; k++) {
        if (ranges[i][k] != o.ranges[i][k]) return false;
      }
    }
    return true;
  }
}

/// 나이 칩: Kotlin When.Age의 kind·n과 같은 말. [periodAgesBase]번째부터는 '더 보기'로 펼치는 어른 나이(#38)
final periodAges = <({String kind, int n, String label})>[
  (kind: '백일', n: 0, label: '백일'),
  (kind: '돌', n: 0, label: '돌'),
  for (var n = 1; n <= 10; n++) (kind: '살', n: n, label: '$n살'),
  (kind: '유치원', n: 0, label: '유치원'),
  (kind: '초등', n: 0, label: '초등학생'),
  (kind: '중등', n: 0, label: '중학생'),
  (kind: '고등', n: 0, label: '고등학생'),
  for (var n = 10; n <= 60; n += 10) (kind: '대', n: n, label: '$n대'),
  (kind: '대', n: 70, label: '70대 이후'),
];

/// 늘 보이는 나이 칩 수(그 뒤는 '더 보기')
const periodAgesBase = 16;

/// 나이 칩 두 개(순번)를 Kotlin "period" 인자로. 순번이 작은 쪽이 앞
Map<String, dynamic> periodAgeArgs(Object? birth, int a, int? b) {
  final lo = b == null || a < b ? a : b, hi = b == null || a > b ? a : b;
  Map<String, dynamic> age(int i) => {'kind': periodAges[i].kind, 'n': periodAges[i].n};
  return {'kind': 'age', 'birth': birth, 'a': age(lo), 'b': age(hi)};
}

/// 나이로 고른 기간을 지금 인물 정보로 다시(#35): 태어난 해를 고치면 기간이, 이름을 고치면 칩 글이 바뀐다.
/// 나이 기간이 아니면 그대로, 그 인물이 지워졌거나 생년이 비었으면 null(기간을 푼다). 홈·검색이 함께 쓴다
Future<PeriodPick?> refreshAgePick(PeriodPick pick, List<Map<String, dynamic>> people) async {
  if (!pick.byAge) return pick;
  // 그 인물이 합쳐졌으면(#34) 남은 인물의 나이로
  final id = pick.sel['person'];
  final s = id is int && mergedId(id) != id ? {...pick.sel, 'person': mergedId(id)} : pick.sel;
  final p = people.where((e) => e['id'] == s['person']).firstOrNull;
  final birth = p?['birth_year'];
  if (p == null || birth == null || s['a'] == null) return null;
  final r = Map<String, dynamic>.from(await channel.invokeMethod('period', periodAgeArgs(birth, s['a'] as int, s['b'] as int?)));
  return PeriodPick.of(r, who: p['name'] as String, sel: s);
}

/// 시트 열기. 닫으면 null, '풀기'면 (pick: null), 고르면 (pick: 고른 기간).
/// ageTab: 나이 탭으로 열기, ageWho·ageLabel: 검색어에서 읽은 나이(#16 "딸 1살 때")가 있으면 그 인물·나이를 미리 고른다.
/// scope(#38): 연도 카드의 사진 수를 무엇으로 셀지 — 'moments'(홈: 순간에 든 사진만, 홈 목록과 맞게) / 'all'(검색: 모든 사진)
Future<({PeriodPick? pick})?> showPeriodSheet(BuildContext context,
        {PeriodPick? current, bool ageTab = false, String? ageWho, String? ageLabel, String scope = 'all'}) =>
    showModalBottomSheet<({PeriodPick? pick})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PeriodSheet(current: current, ageTab: ageTab, ageWho: ageWho, ageLabel: ageLabel, scope: scope),
    );

class PeriodSheet extends StatefulWidget {
  const PeriodSheet({super.key, this.current, this.ageTab = false, this.ageWho, this.ageLabel, this.scope = 'all'});
  final PeriodPick? current;
  final bool ageTab;
  final String? ageWho, ageLabel;
  final String scope;

  @override
  State<PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<PeriodSheet> with SingleTickerProviderStateMixin {
  // 탭(#38): 0 연도(여러 해 토글), 1 기간(두 해 사이 + 직접 고르기), 2 인물 나이
  static const yearsTab = 0, spanTab = 1, agesTab = 2;
  late final TabController tabs;
  List<({int year, int n})> years = [];
  List<Map<String, dynamic>> born = []; // 생년을 넣은 인물
  bool loaded = false;
  // 연도 탭: 고른 해들
  final picked = <int>{};
  // 기간 탭: 시작 달 ~ 끝 달. ya·yb: 연도 카드로 누른 두 해(나이 칩과 같은 방식: 세 번째면 새로)
  int? y1, m1, y2, m2, ya, yb;
  // 인물 나이 탭: 누구, 나이 칩 두 개(순번), 어른 나이를 펼쳤는지
  int? who, a, b;
  bool more = false;
  PeriodPick? result; // 지금 고른 것의 기간(Kotlin이 계산한)
  int asked = 0; // 늦게 온 답은 버린다

  @override
  void initState() {
    super.initState();
    final sel = widget.current?.sel;
    final tab = widget.ageTab || sel?['kind'] == 'age' ? agesTab : sel?['kind'] == 'months' ? spanTab : yearsTab;
    tabs = TabController(length: 3, vsync: this, initialIndex: tab)..addListener(onTab);
    if (sel?['kind'] == 'years') {
      picked.addAll((sel!['years'] as List).cast<int>());
    } else if (sel?['kind'] == 'months') {
      y1 = sel!['y1']; m1 = sel['m1']; y2 = sel['y2']; m2 = sel['m2'];
      if (m1 == 1 && m2 == 12) {
        ya = y1;
        yb = y1 == y2 ? null : y2;
      }
    } else if (sel?['kind'] == 'age') {
      who = sel!['person']; a = sel['a']; b = sel['b'];
    } else if (widget.ageLabel != null) {
      final i = periodAges.indexWhere((e) => e.label == widget.ageLabel);
      if (i >= 0) a = i;
    }
    more = (a ?? 0) >= periodAgesBase || (b ?? 0) >= periodAgesBase; // 어른 나이를 골라 둔 채 열면 펼친 채로
    load();
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = (await channel.invokeMethod('yearCounts', {'scope': widget.scope})) as List? ?? [];
      final ps = await loadPeople();
      if (!mounted) return;
      setState(() {
        // 0장인 해는 뺀다(홈: 순간에 든 사진이 없는 해는 골라도 빈 목록)
        years = [
          for (final e in r)
            if ((e['n'] as num).toInt() > 0) (year: (e['year'] as num).toInt(), n: (e['n'] as num).toInt()),
        ];
        born = ps.where((p) => p['birth_year'] != null).toList()..sort((x, y) => (y['n'] as int).compareTo(x['n'] as int));
        who ??= born.where((p) => p['name'] == widget.ageWho).firstOrNull?['id'] as int? ?? (born.length == 1 ? born.first['id'] as int : null);
        loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => loaded = true);
    }
    resolve();
  }

  void onTab() {
    if (!tabs.indexIsChanging) resolve();
  }

  bool get ageMode => tabs.index == agesTab;

  Map<String, dynamic>? get person => born.where((p) => p['id'] == who).firstOrNull;

  /// 지금 탭에서 고른 것을 Kotlin에 보내 기간으로 바꾼다
  Future<void> resolve() async {
    final n = ++asked;
    final tab = tabs.index;
    Map<String, dynamic>? args, sel;
    String? name;
    if (tab == agesTab) {
      final p = person;
      if (p != null && a != null) {
        args = periodAgeArgs(p['birth_year'], a!, b);
        sel = {'kind': 'age', 'person': who, 'a': a, 'b': b};
        name = p['name'] as String;
      }
    } else if (tab == yearsTab) {
      if (picked.isNotEmpty) {
        final ys = picked.toList()..sort((x, y) => y - x);
        args = {'kind': 'years', 'years': ys};
        sel = {'kind': 'years', 'years': ys};
      }
    } else if (y1 != null && m1 != null && y2 != null && m2 != null) {
      args = {'kind': 'months', 'y1': y1, 'm1': m1, 'y2': y2, 'm2': m2};
      sel = {...args};
    }
    if (args == null) {
      setState(() => result = null);
      return;
    }
    try {
      final r = Map<String, dynamic>.from(await channel.invokeMethod('period', args));
      if (!mounted || n != asked) return;
      setState(() => result = PeriodPick.of(r, who: name, sel: sel!));
    } catch (_) {
      if (mounted && n == asked) setState(() => result = null);
    }
  }

  /// 연도 탭: 해를 누를 때마다 넣었다 뺐다
  void toggleYear(int y) {
    setState(() => picked.contains(y) ? picked.remove(y) : picked.add(y));
    resolve();
  }

  /// 끝 두 개(a·b)를 고르는 규칙(#38, 나이 칩·기간 탭 연도 카드 함께). 하나면 그것을 다시 누르면 풀고 다른 것은 끝 b로.
  /// 둘이면 끝(a 또는 b)을 누르면 그것만 풀고 다른 하나가 남으며, 그 밖을 누르면 그것 하나로 새로
  static ({int? a, int? b}) pickEnds(int? a, int? b, int i) {
    if (a == null) return (a: i, b: null);
    if (b == null) return a == i ? (a: null, b: null) : (a: a, b: i);
    if (i == a) return (a: b, b: null);
    if (i == b) return (a: a, b: null);
    return (a: i, b: null);
  }

  /// 기간 탭: 해 두 개를 차례로 누르면 그 사이 전부(양 끝 포함), 하나면 그 해. 끝 해를 다시 누르면 그 해만 풀고, 그 밖은 새로
  void pickSpanYear(int y) {
    setState(() {
      final e = pickEnds(ya, yb, y);
      ya = e.a;
      yb = e.b;
      if (ya == null) {
        y1 = m1 = y2 = m2 = null;
      } else {
        final z = yb ?? ya!;
        y1 = ya! < z ? ya : z;
        y2 = ya! < z ? z : ya;
        m1 = 1;
        m2 = 12;
      }
    });
    resolve();
  }

  void pickAge(int i) {
    setState(() {
      final e = pickEnds(a, b, i);
      a = e.a;
      b = e.b;
    });
    resolve();
  }

  /// 기간 탭에서 연도 카드를 칠할 해: 한 해 단위로 고른 기간(1월~12월) 안의 해
  bool inSpan(int y) => y1 != null && y2 != null && m1 == 1 && m2 == 12 && y >= y1! && y <= y2!;

  String ym(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}년 ${d.month}월';
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text('기간으로 거르기', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          TabBar(controller: tabs, tabs: const [Tab(text: '연도'), Tab(text: '기간'), Tab(text: '인물 나이')]),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: AnimatedBuilder(
                animation: tabs,
                builder: (context, _) => switch (tabs.index) {
                  agesTab => ageTab(context),
                  spanTab => spanTabView(context),
                  _ => yearsTabView(context),
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Row(children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context, (pick: null)),
                child: const Text('풀기'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('period-apply'),
                  onPressed: r == null ? null : () => Navigator.pop(context, (pick: r)),
                  child: Text(r == null ? '보기' : '${r.label} 보기', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  /// 사진이 있는 해 카드(세 줄씩). on: 칠할 해, tap: 누르면
  Widget yearCards(BuildContext context, bool Function(int y) on, void Function(int y) tap) {
    final cs = Theme.of(context).colorScheme;
    if (loaded && years.isEmpty) return Text('날짜가 있는 사진이 아직 없어요.', style: TextStyle(color: cs.onSurfaceVariant));
    return LayoutBuilder(builder: (context, box) {
      const gap = 8.0;
      final w = (box.maxWidth - gap * 2) / 3;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final e in years)
          SizedBox(
            width: w,
            child: Semantics(
              button: true,
              selected: on(e.year),
              child: Material(
                key: ValueKey('year-${e.year}'),
                color: on(e.year) ? cs.primary : Theme.of(context).cardTheme.color,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12), side: BorderSide(color: on(e.year) ? cs.primary : cs.outlineVariant)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => tap(e.year),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: Column(children: [
                      Text('${e.year}', style: TextStyle(fontWeight: FontWeight.w700, color: on(e.year) ? cs.onPrimary : cs.onSurface)),
                      Text('${fmtInt(e.n)}장', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: on(e.year) ? cs.onPrimary : cs.onSurfaceVariant)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget hint(BuildContext context, String s) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)));

  /// 연도 탭(#38): 여러 해를 골라 그 해들만(사이 해는 빼고)
  Widget yearsTabView(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        hint(context, '여러 해를 고를 수 있어요. 고른 해만 나와요'),
        yearCards(context, picked.contains, toggleYear),
      ]);

  /// 기간 탭(#38): 두 해를 누르면 그 사이 전부. 아래 '직접 고르기'는 달 단위
  Widget spanTabView(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 고를 수 있는 해: 사진이 있는 해의 처음~끝(이미 고른 해도 넣는다 — 해 목록을 읽기 전에 다시 열었을 때)
    final all = [...years.map((e) => e.year), ?y1, ?y2];
    final now = DateTime.now().year;
    final lo = all.isEmpty ? now : all.reduce((x, y) => x < y ? x : y), hi = all.isEmpty ? now : all.reduce((x, y) => x > y ? x : y);
    final yearList = [for (var y = hi; y >= lo; y--) y];
    Widget monthPick(String label, int? y, int? m, void Function(int y, int m) set) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(width: 36, child: Text(label, style: TextStyle(color: cs.onSurfaceVariant))),
            DropdownButton<int>(
              value: y,
              hint: const Text('년'),
              items: [for (final v in yearList) DropdownMenuItem(value: v, child: Text('$v년'))],
              onChanged: (v) => set(v!, m ?? 1),
            ),
            DropdownButton<int>(
              value: m,
              hint: const Text('월'),
              items: [for (var v = 1; v <= 12; v++) DropdownMenuItem(value: v, child: Text('$v월'))],
              onChanged: (v) => set(y ?? hi, v!),
            ),
          ]),
        );
    // 직접 고르면 연도 카드로 누르던 것은 잊는다(다음 카드는 새로 시작)
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      hint(context, '두 해를 누르면 그 사이 전부'),
      yearCards(context, inSpan, pickSpanYear),
      const SizedBox(height: 20),
      Text('직접 고르기', style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface)),
      const SizedBox(height: 4),
      monthPick('시작', y1, m1, (y, m) {
        setState(() { y1 = y; m1 = m; y2 ??= y; m2 ??= m; ya = yb = null; });
        resolve();
      }),
      monthPick('끝', y2, m2, (y, m) {
        setState(() { y2 = y; m2 = m; y1 ??= y; m1 ??= m; ya = yb = null; });
        resolve();
      }),
    ]);
  }

  Widget ageTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (loaded && born.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text('인물에 생년을 넣으면 나이로 거를 수 있어요.', textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, height: 1.5)),
      );
    }
    final r = result;
    final lo = a == null ? null : (b == null || a! < b! ? a! : b!), hi = a == null ? null : (b == null || a! > b! ? a! : b!);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('누구 나이로?', style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface)),
      const SizedBox(height: 8),
      SizedBox(
        height: MediaQuery.textScalerOf(context).scale(12) + 70, // 굵은 테두리·체크 동그라미가 들어가게
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final p in born)
            Semantics(
              key: ValueKey('age-who-${p['id']}'),
              button: true,
              selected: who == p['id'],
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  setState(() => who = p['id'] as int);
                  resolve();
                },
                // 고른 사람은 굵은 테두리 + 오른쪽 아래 체크 동그라미 + 이름 primary, 안 고른 사람은 흐리게(#38)
                child: Opacity(
                  opacity: who == null || who == p['id'] ? 1 : 0.6,
                  child: SizedBox(
                    width: 60,
                    child: Column(children: [
                      const SizedBox(height: 4),
                      Stack(clipBehavior: Clip.none, children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, border: Border.all(color: who == p['id'] ? cs.primary : Colors.transparent, width: 3.5)),
                          child: Padding(
                            padding: const EdgeInsets.all(1),
                            child: FaceAvatar(face: p['face'] as int?, label: p['name'] as String, size: 40),
                          ),
                        ),
                        if (who == p['id'])
                          Positioned(
                            key: ValueKey('age-who-check-${p['id']}'),
                            right: -4,
                            bottom: -4,
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle, border: Border.all(color: cs.surface, width: 2)),
                              child: Icon(Icons.check, size: 13, color: cs.onPrimary),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 4),
                      Text(p['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, fontWeight: who == p['id'] ? FontWeight.w700 : null, color: who == p['id'] ? cs.primary : null)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      Text('몇 살 때?', style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface)),
      const SizedBox(height: 2),
      Text('두 개를 누르면 그 사이 전부', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < (more ? periodAges.length : periodAgesBase); i++)
          ChoiceChip(
            key: ValueKey('age-${periodAges[i].label}'),
            label: Text(periodAges[i].label),
            selected: lo != null && i >= lo && i <= hi!,
            onSelected: (_) => pickAge(i),
          ),
      ]),
      // 어른 나이(#38): 10대~70대 이후는 '더 보기'로
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('age-more'),
          onPressed: () => setState(() => more = !more),
          icon: Icon(more ? Icons.expand_less : Icons.expand_more),
          label: Text(more ? '접기' : '더 보기'),
        ),
      ),
      const SizedBox(height: 8),
      if (r != null && r.age != null)
        // 끝이 없는 기간('70대 이후')은 "…부터"
        Text(DateTime.fromMillisecondsSinceEpoch(r.to).year >= 9999 ? '${r.label} → ${ym(r.from)}부터' : '${r.label} → ${ym(r.from)} ~ ${ym(r.to)}',
            key: const ValueKey('age-preview'), style: TextStyle(fontWeight: FontWeight.w600, color: cs.primary))
      else
        Text(who == null ? '누구 나이인지 골라 주세요.' : '나이를 골라 주세요.', style: TextStyle(color: cs.onSurfaceVariant)),
    ]);
  }
}

/// 홈 인물 칩 줄 맨 앞의 '기간' 칩. 안 골랐으면 테두리 칩 "📅 기간 ▾", 골랐으면 채운 칩 "2023년 ✕"(✕ 터치 40dp)
class PeriodFilterChip extends StatelessWidget {
  const PeriodFilterChip({super.key, required this.pick, required this.onOpen, required this.onClear});
  final PeriodPick? pick;
  final VoidCallback onOpen, onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = pick != null;
    final fg = on ? cs.onPrimary : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        key: const ValueKey('home-period-chip'),
        color: on ? cs.primary : Theme.of(context).cardTheme.color,
        shape: StadiumBorder(side: BorderSide(color: on ? cs.primary : cs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        // 칩 줄(가로 목록)이 높이를 정해 주므로 누르는 곳이 칩 높이 전체가 되게 늘린다
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 0, on ? 2 : 10, 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.calendar_month, size: 18, color: on ? fg : cs.primary),
                const SizedBox(width: 6),
                Text(on ? pick!.label : '기간', style: TextStyle(fontWeight: FontWeight.w600, color: fg)),
                if (!on) Icon(Icons.expand_more, size: 18, color: cs.onSurfaceVariant),
              ]),
            ),
          ),
          if (on)
            IconButton(
              tooltip: '기간 풀기',
              onPressed: onClear,
              icon: const Icon(Icons.close),
              iconSize: 16,
              color: fg,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            ),
        ]),
      ),
    );
  }
}

/// 검색 결과 '이렇게 이해했어요' 줄 끝의 점선 '+ 기간' 칩(기간이 없을 때만)
class AddPeriodChip extends StatelessWidget {
  const AddPeriodChip({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomPaint(
      key: const ValueKey('add-period-chip'),
      foregroundPainter: _DashedStadium(cs.outline),
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add, size: 18, color: cs.primary),
                const SizedBox(width: 4),
                Text('기간', style: TextStyle(fontWeight: FontWeight.w600, color: cs.primary)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedStadium extends CustomPainter {
  const _DashedStadium(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect.deflate(0.75), Radius.circular(size.height / 2)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedStadium old) => old.color != color;
}
