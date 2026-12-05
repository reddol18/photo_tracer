package com.reddol18.photo_tracer

import android.content.ContentValues
import android.content.Context
import android.util.Log
import androidx.work.WorkManager
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 분석 결과 지우기(#42): 앱을 지우지 않고 분석한 내용만 지워 처음 설치한 것처럼 다시 정리하게 한다.
 * 원본 사진(MediaStore)은 읽지도 쓰지도 않는다 — 앱 DB와 앱 전용 파일·설정만 다룬다.
 *
 * 지움: runs 밖의 모든 테이블(photos·vectors·faces·people·face_marks·segments, 앞으로 생길 분석 테이블도),
 *   분석 상태 prefs(묶기 기록, 구간 지문, 검색 인물 풀이 기억), 최근 검색어(ui의 recent — 인물 이름이 들 수 있다),
 *   앱 폴더의 분석 결과 파일(개발용 CSV·얼굴 조각 등).
 * 남김: runs(정리 기록 — 지운 뒤 처리량 시험에 쓴다), 앱 설정 prefs(settings 전부, ui의 색·모드·처음 안내·얼굴 보기,
 *   검색의 성별·칩 안내 봄),
 *   모델 파일(files/models: assets에서 꺼낸 사본, 분석 결과가 아니다).
 * 테이블은 DELETE로 비운다(DB 파일은 그대로): sqlite_sequence가 남아 새 얼굴·인물 번호가 옛 번호와 겹치지 않는다 —
 *   화면에 남은 얼굴 썸네일 캐시·검색 인물 기억이 새 얼굴·인물을 옛 것으로 잘못 보지 않는다.
 *
 * 경쟁 조건: 지우는 동안 [isActive]. Indexer.run·Scanner.scan·IndexWorker.doWork가 이 표시를 보고 바로 끝난다.
 *   도는 정리는 멈추라고 하고(Indexer.requestStop) 실제로 멈출 때까지 기다린 뒤 Indexer의 실행 자리를 차지한다(Indexer.hold) —
 *   그동안 밤 작업이 시작돼도 '이미 실행 중'으로 끝난다. 스캔 잠금(Scanner.locked)과 묶기 잠금(People)도 잡고 지운다.
 *   WAIT_MS 안에 못 멈추면 아무것도 지우지 않고 이유를 돌려준다.
 */
object Wipe {
    const val MODE = "wipe"
    const val NOTE = "분석 결과 지움"
    /** 지우는 중이라 시작하지 않은 정리의 멈춘 이유 */
    const val BUSY = "분석 결과 지우는 중"
    const val WAIT_MS = 45_000L

    /** 남길 테이블. 나머지는 모두 분석에서 나온 것으로 보고 비운다 */
    val KEEP_TABLES = setOf("runs")

    /** 지울 키가 든 prefs 파일. settings(밤 정리 스위치·인물 규칙 판)는 건드리지 않고, ui는 최근 검색어만 지운다 */
    val PREF_FILES = listOf("clusters", "segments", "search_picks", "ui")
    /** ui 안에서 지울 키: 최근 검색어(MainActivity setPref 'recent', 줄바꿈으로 이은 글). 색·모드·처음 안내·얼굴 보기는 남긴다 */
    private val UI_ANALYSIS = setOf("recent")
    /** 판 번호: 지우지 않고 올린다 — 화면이 바뀐 것을 알고 다시 읽는다(#29·#31) */
    const val GEN = "gen"
    /** search_picks 안의 설정: 나의 성별, 인물 칩 안내를 봤는지 */
    private val SEARCH_SETTINGS = setOf("gender", "hint_seen")

    /** 앱 폴더(getExternalFilesDir)의 분석 결과 파일. 개발용 입력(*.txt)은 남긴다 */
    private val OUT_FILES = setOf("fake_scores.csv", "cluster_eval.csv", "people_eval.csv", "search_eval.csv", "search_ab.csv",
        "who_refs.csv", "who_found.csv", "small_eval.csv", "small_found.csv")
    private val OUT_DIRS = setOf("debug_crops", "face_crops")

    /** DB에 있는 테이블 중 비울 것(정렬). 남길 테이블과 SQLite·안드로이드 내부 테이블은 뺀다 */
    fun tablesToClear(existing: Collection<String>): List<String> =
        existing.filter { it !in KEEP_TABLES && !it.startsWith("sqlite_") && it != "android_metadata" }.sorted()

    /** prefs 파일에서 지울 키. 판 번호(gen)는 남겨 올리고, 설정성 키는 남긴다 */
    fun prefKeysToRemove(file: String, keys: Collection<String>): Set<String> = when (file) {
        "clusters", "segments" -> keys.filter { it != GEN }.toSet()
        "search_picks" -> keys.filter { it !in SEARCH_SETTINGS }.toSet()
        "ui" -> keys.filter { it in UI_ANALYSIS }.toSet()
        else -> emptySet()
    }

    /** 앱 폴더의 이 이름이 분석 결과인가 */
    fun isAnalysisFile(name: String): Boolean =
        name in OUT_FILES || name in OUT_DIRS || (name.startsWith("query_vectors_") && name.endsWith(".json"))

    private val active = AtomicBoolean(false)

    /** 지우는 중인가. 정리·스캔이 이걸 보면 시작하지 않는다 */
    fun isActive() = active.get()

    /**
     * 정리를 멈추고 분석 결과를 지운다. 반환 ok: true면 지운 장 수들, false면 why(화면에 보일 이유).
     * 오래 걸릴 수 있어(멈출 때까지 기다림) 화면 요청 줄이 아닌 따로 된 스레드에서 부른다
     */
    fun run(ctx: Context): Map<String, Any?> {
        if (!active.compareAndSet(false, true)) return mapOf("ok" to false, "why" to "이미 지우는 중이에요")
        var held = false
        try {
            val wm = WorkManager.getInstance(ctx)
            Indexer.requestStop() // 도는 정리는 다음 장 전에 끝내고 기록에 '사용자가 멈춤'
            wm.cancelUniqueWork("now"); wm.cancelUniqueWork("scan") // 시작 전인 작업은 취소. 밤 일정은 남긴다(표시로 막는다)
            val until = System.currentTimeMillis() + WAIT_MS
            while (true) {
                if (Scanner.phase == null && Indexer.hold()) { held = true; break }
                if (System.currentTimeMillis() > until) {
                    Log.w("PhotoTracer", "분석 결과 지우기: 정리가 멈추지 않음 (정리 ${Indexer.runningMode}, 스캔 ${Scanner.phase})")
                    return mapOf("ok" to false, "why" to "정리를 멈추지 못했어요. 잠시 뒤 다시 해 주세요.")
                }
                Indexer.requestStop() // 그사이 새로 시작한 정리도 멈추게
                Thread.sleep(200)
            }
            val removed = Scanner.locked { synchronized(People) { clear(ctx) } }
            Search.forget()
            clearPrefs(ctx)
            clearFiles(ctx)
            People.changed(ctx) // 인물 탭·홈·검색이 다시 읽는다
            Log.i("PhotoTracer", "분석 결과 지움: $removed")
            return mapOf("ok" to true) + removed
        } finally {
            if (held) Indexer.release()
            active.set(false)
        }
    }

    /** 한 트랜잭션으로 비우고 기록을 한 줄 남긴다. 반환: 지운 사진·얼굴·장면·인물 수 */
    private fun clear(ctx: Context): Map<String, Int> {
        val w = Db.get(ctx).writableDatabase
        val tables = w.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'", null).use { c ->
            buildList { while (c.moveToNext()) add(c.getString(0)) }
        }
        val n = HashMap<String, Int>()
        val now = System.currentTimeMillis()
        w.beginTransaction()
        try {
            for (t in tablesToClear(tables)) n[t] = w.delete(t, "1", null)
            w.insert("runs", null, ContentValues().apply {
                put("mode", MODE); put("start", now); put("last", now); put("end", now)
                put("photos", n["photos"] ?: 0); put("faces", n["faces"] ?: 0); put("vectors", n["vectors"] ?: 0)
                put("stop", "완료"); put("note", NOTE)
            })
            w.setTransactionSuccessful()
        } finally { w.endTransaction() }
        // 지운 자리를 돌려준다(장면 벡터가 크다). 못 해도 지운 것은 그대로
        try { w.execSQL("VACUUM") } catch (e: Exception) { Log.w("PhotoTracer", "VACUUM 실패: $e") }
        return mapOf("photos" to (n["photos"] ?: 0), "faces" to (n["faces"] ?: 0), "vectors" to (n["vectors"] ?: 0),
            "people" to (n["people"] ?: 0))
    }

    private fun clearPrefs(ctx: Context) {
        for (file in PREF_FILES) {
            val p = ctx.getSharedPreferences(file, Context.MODE_PRIVATE)
            val e = p.edit()
            prefKeysToRemove(file, p.all.keys).forEach { e.remove(it) }
            // 구간 번호를 올린다: 홈·검색 결과의 순간이 비었음을 안다(인물 번호는 People.changed가 올린다)
            if (file == "segments") e.putInt(GEN, p.getInt(GEN, 0) + 1)
            e.commit()
        }
    }

    private fun clearFiles(ctx: Context) {
        val dir = ctx.getExternalFilesDir(null) ?: return
        dir.listFiles()?.filter { isAnalysisFile(it.name) }?.forEach { f: File ->
            if (!f.deleteRecursively()) Log.w("PhotoTracer", "분석 결과 파일 못 지움: ${f.name}")
        }
    }
}
