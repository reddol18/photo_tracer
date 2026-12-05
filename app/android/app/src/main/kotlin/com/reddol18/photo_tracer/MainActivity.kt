package com.reddol18.photo_tracer

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.util.concurrent.Executors

/** 화면(Flutter)과 엔진(Kotlin) 사이 통로. 무거운 일은 작업 스레드에서 하고 결과만 넘긴다. */
class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val thumbs = Executors.newFixedThreadPool(4)
    private val clusterer = Executors.newSingleThreadExecutor() // 다시 묶는 동안에도 다른 화면 요청이 기다리지 않게
    private val wiper = Executors.newSingleThreadExecutor() // 분석 결과 지우기(#42): 정리가 멈출 때까지 기다려도 화면 요청이 막히지 않게
    private val main = Handler(Looper.getMainLooper())
    private var permissionResult: MethodChannel.Result? = null
    private var channel: MethodChannel? = null

    // 개발용 확인 통로 — 출시 전 정리 대상.
    // adb는 한글을 input text로 못 넣어서, 디버그 빌드에서만 am start 인자로 검색어를 받아 검색 화면을 연다.
    //   adb shell am start -n com.reddol18.photo_tracer/.MainActivity --es pt_query "작년 여름 바다"
    //   adb shell am start -n com.reddol18.photo_tracer/.MainActivity --es pt_query_b64 <UTF-8 base64>   (b64 우선)
    // Dart가 시작·재개 때 "debugQuery"로 한 번 가져가고(가져가면 비움), 앱이 떠 있을 때는 onNewIntent에서 "debugQueryReady"로 알린다.
    private var debugQuery: String? = null
    private fun debuggable() = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private fun readDebugQuery(intent: Intent?) {
        if (intent == null || !debuggable()) return
        val q = try {
            intent.getStringExtra("pt_query_b64")?.let { String(android.util.Base64.decode(it, android.util.Base64.DEFAULT), Charsets.UTF_8) }
        } catch (e: IllegalArgumentException) {
            Log.w("PhotoTracer", "pt_query_b64 해독 실패: $e"); null
        } ?: intent.getStringExtra("pt_query")
        // 같은 intent를 다시 읽지 않게 지운다(화면 회전·재생성 때)
        intent.removeExtra("pt_query_b64"); intent.removeExtra("pt_query")
        if (!q.isNullOrBlank()) { debugQuery = q.trim(); Log.i("PhotoTracer", "개발용 검색어 받음: $debugQuery") }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readDebugQuery(intent)
        if (debugQuery != null) channel?.invokeMethod("debugQueryReady", null)
    }

    private val permissions = buildList {
        add(if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES else Manifest.permission.READ_EXTERNAL_STORAGE)
        // 위치 가리기가 29부터라 28에는 이 권한이 없다. 사진 권한은 [0] 그대로 (#26)
        if (Build.VERSION.SDK_INT >= 29) add(Manifest.permission.ACCESS_MEDIA_LOCATION)
        if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS)
    }

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    private fun photosGranted() = granted(permissions[0])

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val db = Db.get(this)
        // 인물 붙이는 규칙이 바뀐 버전이면 한 번 다시 붙인다 (작업 스레드 첫 일이라 화면 요청보다 먼저 끝난다)
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        if (prefs.getInt("who_rule", 0) < Who.RULE) worker.execute {
            Who(this).assignAll()
            prefs.edit().putInt("who_rule", Who.RULE).apply()
            People.changed(this) // 화면 밖에서 인물 지정이 바뀜(#29)
        }
        readDebugQuery(intent) // 개발용 확인 통로 — 출시 전 정리 대상 (차가운 시작)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app")
        channel!!.setMethodCallHandler { call, result ->
            fun bg(pool: java.util.concurrent.ExecutorService = worker, block: () -> Any?) = pool.execute {
                try {
                    val v = block().takeUnless { it is Unit } // 돌려줄 값이 없는 일(Unit)은 채널이 못 실어 나른다
                    main.post { result.success(v) }
                } catch (e: Throwable) {
                    Log.e("PhotoTracer", "${call.method} 실패", e)
                    main.post { result.error(call.method, e.toString(), null) }
                }
            }
            when (call.method) {
                "status" -> bg { status(db) }
                "requestPermissions" -> {
                    permissionResult = result
                    requestPermissions(permissions.toTypedArray(), 1)
                }
                "openBatterySettings" -> {
                    // 배터리 최적화 목록 화면(권한 불필요). 이 앱만 바로 묻는 창은 Play 정책상 제한된 권한이 필요해 쓰지 않는다(#41).
                    // 목록 화면이 없는 기기면 앱 정보 화면으로
                    try { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) } catch (e: Exception) {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    }
                    result.success(null)
                }
                "openAppSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "openVendorSettings" -> {
                    val screens = call.argument<List<List<String>>>("screens").orEmpty().mapNotNull { s ->
                        if (s.size == 2) s[0] to s[1] else null
                    }
                    openVendorSettings(screens); result.success(null)
                }
                "scan" -> {
                    if (photosGranted()) { if (IndexWorker.nightOn(this)) IndexWorker.scheduleNight(this); IndexWorker.scanNow(this) }
                    // 개발용 평가(앱 폴더에 트리거 txt를 넣었을 때만 파일을 쓴다). 릴리스는 부르지도 않고, 함수 안에서도 한 번 더 막는다(Dev)
                    if (Dev.enabled) {
                        worker.execute { try { Search(this).debugEval() } catch (e: Exception) { Log.w("PhotoTracer", "search_eval 실패: $e") } }
                        worker.execute { try { Search(this).debugAB() } catch (e: Exception) { Log.w("PhotoTracer", "search_ab 실패: $e") } }
                        worker.execute { try { Search(this).debugPeople() } catch (e: Exception) { Log.w("PhotoTracer", "people_eval 실패: $e") } }
                        clusterer.execute { try { People(this).debugEval() } catch (e: Exception) { Log.w("PhotoTracer", "cluster_eval 실패: $e") } }
                        clusterer.execute { try { Who(this).debugSmall() } catch (e: Exception) { Log.w("PhotoTracer", "small_eval 실패: $e") } }
                        clusterer.execute { try { Who(this).debugFaceCrops() } catch (e: Exception) { Log.w("PhotoTracer", "face_crops 실패: $e") } }
                    }
                    result.success(null)
                }
                "setNight" -> { IndexWorker.setNight(this, call.argument<Boolean>("on") == true); result.success(null) }
                "startNow" -> { IndexWorker.startNow(this); result.success(null) }
                "stopNow" -> { IndexWorker.stopNow(this); result.success(null) }
                // 분석 결과 지우기(#42): 정리를 멈추고 분석 테이블·캐시를 비운 뒤 갤러리를 다시 읽는다(분석은 밤 정리·지금 시작이).
                // 원본 사진은 건드리지 않는다. 반환 {ok, why?, photos, faces, vectors, people}
                "wipeAnalysis" -> bg(wiper) {
                    Wipe.run(this).also { if (it["ok"] == true && photosGranted()) IndexWorker.scanNow(this, replace = true) }
                }
                // picks: 사용자가 칩에서 바꾼 인물 풀이 {낱말: [인물 id]} (#5)
                "search" -> bg {
                    val picks = call.argument<Map<String, List<Number>>>("picks")?.mapValues { (_, v) -> v.map { it.toLong() } } ?: emptyMap()
                    // from/to(ms): 기간 시트에서 고른 기간(#17), 검색어 속 시기 말보다 우선
                    // agePerson(#38): 시트에서 나이로 고른 기간의 주인 — 그 사람의 사진만(인물 조건으로 더한다)
                    Search(this).search(call.argument<String>("q") ?: "", picks, span = span(call),
                        agePerson = call.argument<Number>("agePerson")?.toLong())
                }
                // 기간 시트(#17): 고른 달·나이를 기간으로(When.sheet), 사진이 있는 해와 사진 수
                "period" -> bg { When.sheet(call.arguments as Map<String, Any?>) }
                // scope(#38): "moments"(홈: 순간에 든 사진만) / "all"·없음(검색: 모든 사진)
                "yearCounts" -> bg { Moments(this).years(call.argument<String>("scope")) }
                "searchHintSeen" -> bg { Search(this).hintSeen() }
                "gender" -> bg { Search(this).gender() }
                "setGender" -> bg { Search(this).setGender(call.argument<String>("g")) }
                // 검색 결과의 순간(#32): 번호(id)는 스캔마다 다시 매겨지니 표지 사진(photo)·시작~끝(start·end)으로 지금 구간을 찾는다
                "segmentPhotos" -> bg {
                    val seg = segmentOf(call)
                    if (seg == null) emptyList() else ids(db, "SELECT id FROM photos WHERE segment = ? ORDER BY taken_at", seg.toString())
                }
                "persons" -> bg {
                    val out = ArrayList<Map<String, Any>>()
                    // known: 이미 등록한 사람의 묶음인가 — 화면에서 접어 둔다(#6). '아니에요' 얼굴은 분모에서 뺀다(#28, People.known)
                    db.readableDatabase.rawQuery(People.PERSONS_SQL, null).use {
                        while (it.moveToNext()) out.add(mapOf("id" to it.getLong(0), "n" to it.getInt(1), "face" to cover(db, it.getLong(0)),
                            "known" to People.known(total = it.getInt(2), named = it.getInt(3), rejected = it.getInt(4))))
                    }
                    out
                }
                "personPhotos" -> bg { People(this).photos(call.argument<Number>("id")!!.toLong()) }
                "recluster" -> bg(clusterer) { People(this).full() }
                "clusterInfo" -> bg { People(this).info() }
                // 등록한 인물
                "people" -> bg { Who(this).people() }
                "whoPhotos" -> bg { Who(this).photos(call.argument<Number>("id")!!.toLong()) }
                "whoCreate" -> bg {
                    Who(this).create(call.argument<String>("name")!!, call.argument("relation"), call.argument<Number>("birth_year")?.toInt(),
                        longs(call.argument("faces")))
                }
                "whoUpdate" -> bg {
                    Who(this).update(call.argument<Number>("id")!!.toLong(), call.argument<String>("name")!!, call.argument("relation"),
                        call.argument<Number>("birth_year")?.toInt())
                }
                "whoDelete" -> bg { Who(this).delete(call.argument<Number>("id")!!.toLong()) }
                "whoMark" -> bg { Who(this).mark(call.argument<Number>("id")!!.toLong(), longs(call.argument("faces")), call.argument<Boolean>("ok") == true) }
                "whoConfirm" -> bg { Who(this).confirmPhotos(call.argument<Number>("id")!!.toLong(), longs(call.argument("photos"))) }
                "whoReject" -> bg { Who(this).rejectPhotos(call.argument<Number>("id")!!.toLong(), longs(call.argument("photos"))) }
                // 인물 추측에서 뺀 이미지 (1 화면 캡처, 2 만든 이미지) — 잘못 뺀 게 없나 사람이 보게
                "fakePhotos" -> bg { ids(db, "SELECT id FROM photos WHERE fake = ? ORDER BY COALESCE(taken_at, received_at, 0) DESC",
                    call.argument<Number>("kind").toString()) }
                "fakeCounts" -> bg { (1..2).map { k -> db.count("SELECT COUNT(*) FROM photos WHERE fake = ?", k.toString()) } }
                "whoRejectAll" ->bg { Who(this).rejectAll(call.argument<Number>("photo")!!.toLong()) }
                "whoMerge" ->bg { Who(this).merge(longs(call.argument("ids"))) }
                // 지운 사진(#37)은 오류 대신 null: 화면이 '지워졌어요'로 보인다. 다른 오류는 그대로 오류
                "thumb" -> bg(thumbs) { call.argument<Number>("id")!!.toLong().let { id -> orGone("thumb", id) { thumb(id, call.argument<Int>("size") ?: 256) } } }
                "photo" -> bg(thumbs) { call.argument<Number>("id")!!.toLong().let { id -> orGone("photo", id) { photo(id, call.argument<Int>("max") ?: 1600) } } }
                "faceThumb" -> bg(thumbs) { call.argument<Number>("id")!!.toLong().let { id -> orGone("faceThumb", id) { faceThumb(id, call.argument<Int>("size") ?: 160) } } }
                // 떠 있는 검색 결과·뷰어가 구간이 바뀐 뒤(#37) 지금도 있는 사진만 추린다(순서 그대로)
                "alivePhotos" -> bg { Moments(this).alive(longs(call.argument("ids"))) }
                // 떠 있는 검색 결과의 칸(#37): 칸마다 지금 장 수·표지, 사라졌으면 null
                "checkMoments" -> bg { Moments(this).check(call.argument<List<Map<String, Any?>>>("items").orEmpty()) }
                "photoInfo" -> bg {
                    val id = call.argument<Number>("id").toString()
                    // 얼굴 위치(사진 대비 0~1)와 묶인 인물 — 사진 위에 상자로 그린다
                    val faces = ArrayList<Map<String, Any?>>()
                    db.readableDatabase.rawQuery("SELECT id, x, y, w, h, person, who, maybe, who_sim FROM faces WHERE photo_id = ?", arrayOf(id)).use {
                        val n = { i: Int -> if (it.isNull(i)) null else it.getLong(i) }
                        while (it.moveToNext()) faces.add(mapOf("id" to it.getLong(0), "x" to it.getDouble(1), "y" to it.getDouble(2),
                            "w" to it.getDouble(3), "h" to it.getDouble(4), "person" to n(5), "who" to n(6), "maybe" to n(7),
                            "sim" to (if (it.isNull(8)) null else it.getDouble(8))))
                    }
                    db.readableDatabase.rawQuery("SELECT taken_at, date_source, received_at, name FROM photos WHERE id = ?", arrayOf(id)).use {
                        if (!it.moveToFirst()) null else mapOf("taken" to (if (it.isNull(0)) null else it.getLong(0)),
                            "date_source" to it.getString(1), "received" to (if (it.isNull(2)) null else it.getLong(2)), "faces" to faces)
                    }
                }
                "runs" -> bg {
                    val out = ArrayList<Map<String, Any?>>()
                    db.readableDatabase.rawQuery("SELECT * FROM runs ORDER BY id DESC LIMIT 50", null).use { c ->
                        while (c.moveToNext()) out.add((0 until c.columnCount).associate { i ->
                            c.getColumnName(i) to when (c.getType(i)) {
                                android.database.Cursor.FIELD_TYPE_INTEGER -> c.getLong(i)
                                android.database.Cursor.FIELD_TYPE_FLOAT -> c.getDouble(i)
                                android.database.Cursor.FIELD_TYPE_NULL -> null
                                else -> c.getString(i)
                            }
                        })
                    }
                    out
                }
                "exportQueryVectors" -> bg { Search(this).exportQueryVectors() }
                // 개발용 확인 통로 — 출시 전 정리 대상: adb로 받은 검색어를 한 번 넘기고 비운다(릴리스는 늘 null)
                "debugQuery" -> { val q = debugQuery; debugQuery = null; result.success(q) }
                // 시작 화면(#21): 12(31) 미만은 시스템 시작 화면이 이미 그라데이션이라 Flutter가 처음부터 다 보이게 그린다
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                // 뒤로가기(#30): 홈에서 뒤로가기는 finish 대신 작업을 뒤로 보낸다. 액티비티·엔진이 그대로라 다시 열면 보던 화면
                "background" -> result.success(moveTaskToBack(true))
                // 화면 설정(대표 색·화면 모드·처음 안내 봄·최근 검색어): 문자열 하나씩
                "pref" -> bg { getSharedPreferences("ui", MODE_PRIVATE).getString(call.argument<String>("key"), null) }
                "setPref" -> bg {
                    val key = call.argument<String>("key")!!
                    val v = call.argument<String>("value")
                    getSharedPreferences("ui", MODE_PRIVATE).edit().apply { if (v == null) remove(key) else putString(key, v) }.apply()
                }
                // 홈: 순간(시간 구간) 목록과 한 순간의 사진, 인물을 고르면 그 인물만
                "moments" -> bg {
                    Moments(this).list(call.argument<Number>("offset")?.toInt() ?: 0, call.argument<Number>("limit")?.toInt() ?: 40,
                        call.argument<Number>("person")?.toLong(), span(call))
                }
                // 빠른 이동 막대(#19): 같은 거르기에서 연·월별 목록 위치
                "monthIndex" -> bg { Moments(this).monthIndex(call.argument<Number>("person")?.toLong(), span(call)) }
                "momentPhotos" -> bg {
                    val seg = segmentOf(call) // 홈 카드도 번호만 믿지 않는다(#32)
                    if (seg == null) emptyList() else Moments(this).photos(seg, call.argument<Number>("person")?.toLong(), span = span(call))
                }
                "reviewQueue" -> bg { Moments(this).review(call.argument<Number>("limit")?.toInt() ?: 100) }
                // 사진 크게 보기의 공유·갤러리에서 열기: 사진 원본은 다른 앱이 MediaStore 주소로 읽는다
                "share", "openInGallery" -> {
                    val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, call.argument<Number>("id")!!.toLong())
                    val intent = if (call.method == "share")
                        Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/*").putExtra(Intent.EXTRA_STREAM, uri)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null)
                    else Intent(Intent.ACTION_VIEW).setDataAndType(uri, "image/*").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    try { startActivity(intent); result.success(true) } catch (e: Exception) {
                        Log.w("PhotoTracer", "${call.method} 못 엶", e); result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        permissionResult?.success(photosGranted())
        permissionResult = null
    }

    private fun status(db: Db): Map<String, Any?> {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        val n = { sql: String -> db.count(sql) }
        return mapOf(
            "photos_permission" to photosGranted(),
            "notifications" to (Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS)),
            "battery_exempt" to pm.isIgnoringBatteryOptimizations(packageName),
            // 제조사 안내는 화면(lib/vendors.dart)이 둘 다 보고 고른다 (예: 예전 Honor는 HUAWEI/HONOR)
            "manufacturer" to Build.MANUFACTURER,
            "brand" to Build.BRAND,
            "running" to Indexer.isRunning(),
            "rest_why" to Indexer.restWhy,
            "rest_left" to ((Indexer.restUntil - System.currentTimeMillis()) / 1000).coerceAtLeast(0),
            "night_on" to IndexWorker.nightOn(this),
            "scan_phase" to Scanner.phase,
            "scan_done" to Scanner.done,
            "scan_total" to Scanner.total,
            "photos" to n("SELECT COUNT(*) FROM photos"),
            "failed" to n("SELECT COUNT(*) FROM photos WHERE failed = 1"),
            "faces_done" to n("SELECT COUNT(*) FROM photos WHERE faces_done = 1"),
            "segments" to n("SELECT COUNT(*) FROM segments"),
            "vec_needed" to n("SELECT COUNT(*) FROM photos p WHERE p.failed = 0 AND ${Db.NEEDS_VECTOR}"),
            "vec_done" to n("SELECT COUNT(*) FROM photos p JOIN vectors v ON v.photo_id = p.id WHERE p.failed = 0 AND ${Db.NEEDS_VECTOR}"),
            "faces" to n("SELECT COUNT(*) FROM faces"),
            // 얼굴 벡터를 새 방식(Models.FACE_VER)으로 다시 만들어야 하는 사진(얼굴 있는 사진)과 끝낸 사진
            "reface_needed" to n("SELECT COUNT(*) FROM photos p WHERE p.faces_done = 1 AND EXISTS (SELECT 1 FROM faces WHERE photo_id = p.id)"),
            "reface_done" to n("SELECT COUNT(*) FROM photos p WHERE p.faces_done = 1 AND p.face_ver >= ${Models.FACE_VER} AND EXISTS (SELECT 1 FROM faces WHERE photo_id = p.id)"),
            "persons" to n("SELECT COUNT(*) FROM (SELECT person FROM faces WHERE person IS NOT NULL GROUP BY person HAVING COUNT(*) >= ${People.MIN_SHOW})"),
            // 다시 묶기·밤 정리·지금 정리가 묶음·인물 지정을 바꿀 때마다 오르는 번호(#29). 화면이 바뀐 것을 보고 다시 읽는다
            "people_gen" to People.gen(this),
            // 스캔이 구간(번호·장 수·표지)을 바꿀 때마다 오르는 번호(#31). 홈이 순간을 제자리에서 다시 읽는다
            "segments_gen" to Scanner.galleryGen(this),
        )
    }

    /** 화면이 넘긴 순간(id·photo·start·end)을 지금 구간 번호로(#32, Moments.resolve) */
    private fun segmentOf(call: io.flutter.plugin.common.MethodCall): Long? = Moments(this).resolve(call.argument<Number>("id")?.toLong(),
        call.argument<Number>("photo")?.toLong(), call.argument<Number>("start")?.toLong(), call.argument<Number>("end")?.toLong())

    /**
     * 제조사가 따로 두는 백그라운드 설정 화면. 어느 화면을 열지는 화면 쪽 표(lib/vendors.dart)가 골라 넘긴다.
     * 화면 이름은 OS 버전마다 달라 앞에서부터 열어 보고, 다 안 되면 앱 정보로. 못 연 것은 로그로 남긴다.
     * resolveActivity는 Android 11+ 패키지 가시성 때문에 AndroidManifest <queries>에 그 패키지가 있어야 보인다.
     * 안 보여도 startActivity는 될 수 있어 try로 한 번 더 열어 본다.
     */
    private fun openVendorSettings(screens: List<Pair<String, String>>) {
        for ((pkg, cls) in screens) {
            val intent = Intent().setClassName(pkg, cls)
            if (intent.resolveActivity(packageManager) == null) Log.i("PhotoTracer", "설정 화면 안 보임(없거나 가시성): $pkg/$cls")
            try {
                startActivity(intent)
                Log.i("PhotoTracer", "설정 화면 엶: $pkg/$cls")
                return
            } catch (e: Exception) {
                Log.w("PhotoTracer", "설정 화면 못 엶: $pkg/$cls ($e)")
            }
        }
        try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        } catch (e: Exception) {
            Log.w("PhotoTracer", "앱 정보도 못 엶", e)
        }
    }

    private fun ids(db: Db, sql: String, arg: String): List<Long> =
        db.readableDatabase.rawQuery(sql, arrayOf(arg)).use { c -> buildList { while (c.moveToNext()) add(c.getLong(0)) } }

    /** 묶음의 표지 얼굴: 가장 큰 얼굴 */
    private fun longs(v: List<Number>?): List<Long> = v?.map { it.toLong() } ?: emptyList()

    /** 화면이 보낸 기간 거르기(#17): ranges([[from, to], …] ms, #38)가 있으면 그것, 없으면 옛 from/to. 없으면 null(거르지 않음) */
    private fun span(call: io.flutter.plugin.common.MethodCall): Span? {
        val rs = call.argument<List<*>>("ranges")
        if (rs != null) return Span.ofRanges(rs.map { (it as? List<*>)?.map { v -> v as? Number } ?: emptyList() })
        return Span.of(call.argument<Number>("from")?.toLong(), call.argument<Number>("to")?.toLong())
    }

    private fun cover(db: Db, person: Long): Long =
        db.readableDatabase.rawQuery("SELECT id FROM faces WHERE person = ? ORDER BY w * h DESC LIMIT 1", arrayOf(person.toString()))
            .use { if (it.moveToFirst()) it.getLong(0) else 0L }

    /**
     * 갤러리에서 지운 사진(#37): 스캔이 DB에서 빼기 전·뺀 뒤에도 화면이 옛 id를 요청할 수 있다.
     * 파일 없음은 예외 스택(E) 대신 한 줄 W 로그와 null. 다른 예외는 그대로 던진다(bg가 E 로그 + 채널 오류)
     */
    private inline fun <T> orGone(what: String, id: Long, block: () -> T): T? = try {
        block()
    } catch (e: FileNotFoundException) {
        Log.w("PhotoTracer", "$what id=$id 파일 없음(지운 사진)")
        null
    }

    /** 원본이 받은 썸네일보다 크지 않아 다시 읽을 필요가 없을 때 디코딩을 멈추려고 던진다 */
    private class NotBigger : Exception()

    /** MediaStore가 아는 원본 크기 (모르면 0x0) */
    private fun mediaSize(id: Long): Pair<Int, Int> = try {
        contentResolver.query(
            ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id),
            arrayOf(MediaStore.Images.Media.WIDTH, MediaStore.Images.Media.HEIGHT), null, null, null,
        )?.use { c -> if (c.moveToFirst()) c.getInt(0) to c.getInt(1) else null } ?: (0 to 0)
    } catch (e: Exception) { 0 to 0 }

    /**
     * 썸네일: 긴 변 size px. loadThumbnail(MediaStore 캐시·EXIF 썸네일)이 요청보다 많이 작게 주면(0.8배 미만)
     * 원본이 그보다 클 때 ImageDecoder로 원본에서 긴 변 size로 줄여 다시 읽는다(회전 반영). 실패하면 받은 것 그대로.
     * 원본 자체가 작은 사진은 그대로 둔다(로그로만 본다).
     */
    private fun thumb(id: Long, size: Int): ByteArray {
        val t0 = SystemClock.elapsedRealtime()
        val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
        var bmp = Thumbs.load(this, uri, size) // 28은 여기서 이미 원본을 긴 변 size로 줄여 읽는다 (#26)
        val got = maxOf(bmp.width, bmp.height)
        var via = if (Build.VERSION.SDK_INT >= 29) "thumb" else "decode"
        // 28은 이미 원본에서 읽었다: 작게 나왔으면 원본이 작은 것이라 다시 읽지 않는다
        val small = Build.VERSION.SDK_INT >= 29 && got < size * 0.8
        var orig = if (THUMB_LOG || small) mediaSize(id) else 0 to 0
        if (small && (maxOf(orig.first, orig.second) == 0 || maxOf(orig.first, orig.second) > got)) {
            try {
                bmp = ImageDecoder.decodeBitmap(ImageDecoder.createSource(contentResolver, uri)) { dec, info, _ ->
                    val w = info.size.width
                    val h = info.size.height
                    orig = w to h
                    if (maxOf(w, h) <= got) throw NotBigger() // 원본도 작다: 머리만 읽고 멈춘다
                    val s = size.toDouble() / maxOf(w, h)
                    if (s < 1) dec.setTargetSize((w * s).toInt().coerceAtLeast(1), (h * s).toInt().coerceAtLeast(1))
                    dec.allocator = ImageDecoder.ALLOCATOR_SOFTWARE // compress하려면 소프트웨어 비트맵이어야 한다
                }.also { bmp.recycle() }
                via = "decode"
            } catch (e: NotBigger) {
            } catch (e: Exception) {
                if (THUMB_LOG) Log.i(THUMB_TAG, "thumb id=$id decode 실패: ${e.javaClass.simpleName}")
            }
        }
        val w = bmp.width
        val h = bmp.height
        val out = jpeg(bmp)
        if (THUMB_LOG) Log.i(THUMB_TAG, "thumb id=$id req=$size got=${w}x$h orig=${orig.first}x${orig.second} via=$via ms=${SystemClock.elapsedRealtime() - t0}")
        return out
    }

    companion object {
        /**
         * 썸네일 측정 로그(디버그·릴리스 모두). 보기: adb logcat -s PT-thumb
         * 2026-11-12 레드미 실측: 89장 중 86장이 loadThumbnail이 요청의 0.8배 미만이라 원본에서 다시 읽음(평균 0.26초, 최대 0.48초), 원본이 작은 사진 0장. 다 재서 끔
         */
        const val THUMB_LOG = false
        const val THUMB_TAG = "PT-thumb"
    }

    /** 크게 보기용: 원본을 긴 변 max px로 줄여 읽는다(회전 정보 반영). 썸네일(loadThumbnail)은 크게 보면 뭉개진다 */
    private fun photo(id: Long, max: Int): ByteArray {
        val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
        return jpeg(Thumbs.decode(this, uri, max))
    }

    /** 얼굴 조각. 기본 160px, '이 사람 맞나요?'처럼 크게 보일 때는 더 크게 */
    private fun faceThumb(faceId: Long, size: Int): ByteArray? = Who(this).faceBitmap(faceId, size.coerceIn(96, 384))?.let { jpeg(it) }

    private fun jpeg(bmp: Bitmap): ByteArray =
        ByteArrayOutputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it); bmp.recycle(); it.toByteArray() }
}
