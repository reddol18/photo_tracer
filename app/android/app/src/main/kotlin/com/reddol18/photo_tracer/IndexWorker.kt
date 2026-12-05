package com.reddol18.photo_tracer

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.TimeUnit

/**
 * 밤 작업 일정. 충전 중일 때 15분마다 깨어나 남은 사진을 이어 한다(이미 돌고 있으면 그대로 둔다).
 * 밤 정리(mode "night")는 포그라운드 서비스(FGS) 없이 돈다(#41, Play 정책: 저절로 도는 분석은 FGS 종류에 맞지 않는다).
 *   일반 작업이라 시스템이 약 10분 뒤 멈추고(시간 초과), 다음 15분 주기에 이어 한다 — Indexer가 한 장마다 DB에 쓰므로
 *   끊겨도 잃는 것은 많아야 한 장이다. 시간 초과는 정상적인 조각 끝이라 기록(runs.stop)에 그렇게 남긴다.
 *   FGS가 아니니 진행 알림도 띄우지 않는다(진행은 앱 화면에서 본다).
 * '지금 시작'(mode "now")과 갤러리 스캔(mode "scan")은 사용자가 시작한 작업이라 FGS(데이터 동기화 종류)로 올린다 —
 *   알림창에 진행률이 보인다. 못 띄우면 FGS 없이 돈다. 어느 쪽이었는지 기록(runs.note)에 남긴다.
 */
class IndexWorker(ctx: Context, params: WorkerParameters) : CoroutineWorker(ctx, params) {
    companion object {
        const val CHANNEL = "index"
        const val NOTE_ID = 1

        fun scheduleNight(ctx: Context) {
            val req = PeriodicWorkRequestBuilder<IndexWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiresCharging(true).build())
                .setInputData(workDataOf("mode" to "night"))
                .build()
            WorkManager.getInstance(ctx).enqueueUniquePeriodicWork("night", ExistingPeriodicWorkPolicy.KEEP, req)
        }

        private fun prefs(ctx: Context) = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)

        /** 밤에 자동 정리 스위치. 처음에는 켜져 있다 */
        fun nightOn(ctx: Context) = prefs(ctx).getBoolean("night", true)

        /** 끄면 일정을 지우고 도는 밤 작업도 멈춘다(시험 작업은 그대로). 시스템 자동 시작이 앱을 깨워도 doWork에서 바로 끝난다 */
        fun setNight(ctx: Context, on: Boolean) {
            prefs(ctx).edit().putBoolean("night", on).apply()
            if (on) {
                scheduleNight(ctx)
            } else {
                if (Indexer.runningMode == "night") Indexer.requestStop()
                WorkManager.getInstance(ctx).cancelUniqueWork("night")
            }
        }

        /** 시험용: 충전·화면 조건 없이 지금 돌린다 */
        fun startNow(ctx: Context) {
            val req = OneTimeWorkRequestBuilder<IndexWorker>().setInputData(workDataOf("mode" to "now")).build()
            WorkManager.getInstance(ctx).enqueueUniqueWork("now", ExistingWorkPolicy.KEEP, req)
        }

        /** 도는 작업은 스스로 끝내게 하고(기록에 '사용자가 멈춤'), 아직 시작 전인 시험 작업은 취소한다 */
        fun stopNow(ctx: Context) {
            if (Indexer.isRunning()) Indexer.requestStop() else WorkManager.getInstance(ctx).cancelUniqueWork("now")
        }

        /** 갤러리 스캔만. 앱 화면에서 돌리면 샤오미가 앱을 얼려(GreezeManager) 다른 앱으로 가면 멈춘다 — FGS로 올린다 */
        /** replace: 분석 결과를 지운 뒤(#42) — 지우는 동안 시작해 아무것도 안 하고 끝나 가는 스캔이 새 스캔을 막지 않게 바꿔 건다 */
        fun scanNow(ctx: Context, replace: Boolean = false) {
            val req = OneTimeWorkRequestBuilder<IndexWorker>().setInputData(workDataOf("mode" to "scan")).build()
            WorkManager.getInstance(ctx).enqueueUniqueWork("scan", if (replace) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP, req)
        }
    }

    private val mode = inputData.getString("mode") ?: "night"

    override suspend fun doWork(): Result {
        if (Wipe.isActive()) { // 분석 결과를 지우는 중(#42): 끝나면 지우기가 스캔을 다시 건다
            Log.i("PhotoTracer", "작업($mode): 분석 결과 지우는 중이라 건너뜀")
            return Result.success()
        }
        if (mode == "night" && !nightOn(applicationContext)) {
            Log.i("PhotoTracer", "밤 작업: 스위치가 꺼져 있음")
            return Result.success()
        }
        val night = mode == "night"
        val note = if (night) StopNote.NIGHT_NOTE else try {
            setForeground(foregroundInfo(0, 0))
            "FGS dataSync"
        } catch (e: Throwable) {
            Log.w("PhotoTracer", "FGS를 띄우지 못함", e)
            "FGS 못 띄움: ${e.javaClass.simpleName}"
        }
        var last = 0 to 0
        val indexer = Indexer(applicationContext, mode, { isStopped }, { done, total ->
            last = done to total
            if (done % 10 == 0 || done == total) notify(done, total)
        }) { why -> notify(last.first, last.second, if (why == null) "사진 정리 중" else "잠시 쉬는 중 ($why)") }
        try {
            // 멈추라는 신호가 오면 코루틴이 취소되어 이 블록 뒤는 돌지 않는다 — 멈춘 이유는 블록 안에서 남긴다
            withContext(Dispatchers.IO) {
                val changed = Scanner(applicationContext).scan { done, total -> notify(done, total, "갤러리 읽는 중") }
                if (mode == "scan") return@withContext
                // 다 끝난 뒤에도 충전 중이면 15분마다 깨어난다 — 새 사진이 없으면 기록을 남기지 않고 끝낸다.
                // 지워진 사진만 있으면 얼굴이 빠졌으니 인물만 다시 묶는다
                if (night && !indexer.hasWork()) {
                    if (changed > 0) { People(applicationContext).cluster(); Who(applicationContext).assignAll(); People.changed(applicationContext) }
                    Log.i("PhotoTracer", "밤 작업: 할 일 없음 (바뀐 사진 $changed)")
                    return@withContext
                }
                // 앞 조각이 멈춘 뒤 프로세스가 얼었다가 지금 깨어나 아직 마무리 중일 수 있다(한 장 안에 끝난다) — 잠깐 기다린다
                if (night) {
                    var waited = 0
                    while (Indexer.runningMode == "night" && waited < 30 && !isStopped) { Thread.sleep(1_000); waited++ }
                }
                val stop = indexer.run(note)
                if (isStopped && stop != Indexer.USER_STOP && Build.VERSION.SDK_INT >= 31) indexer.stoppedBy(StopNote.of(mode, stopReason))
                Log.i("PhotoTracer", "밤 작업 끝($mode): $stop")
            }
        } finally {
            // FGS 알림은 WorkManager가 거둔다(앱이 지우려 해도 FGS 알림은 남는다). FGS를 못 띄웠을 때 남은 진행 알림만 지운다
            if (!night) try { applicationContext.getSystemService(NotificationManager::class.java).cancel(NOTE_ID) } catch (_: Exception) {}
        }
        return Result.success()
    }

    /** 밤 정리는 FGS가 아니라 진행 알림을 띄우지 않는다 */
    private fun notify(done: Int, total: Int, title: String = "사진 정리 중") {
        if (mode == "night") return
        val nm = applicationContext.getSystemService(NotificationManager::class.java)
        try { nm.notify(NOTE_ID, notification(done, total, title)) } catch (_: SecurityException) {}
    }

    private fun notification(done: Int, total: Int, title: String = "사진 정리 중"): android.app.Notification {
        val nm = applicationContext.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "사진 정리", NotificationManager.IMPORTANCE_LOW))
        }
        return NotificationCompat.Builder(applicationContext, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_gallery)
            .setContentTitle(title)
            .setContentText(if (total > 0) "%,d / %,d장".format(done, total) else "준비 중")
            .setProgress(total, done, total == 0)
            .setOngoing(true)
            .setSilent(true)
            .build()
    }

    private fun foregroundInfo(done: Int, total: Int): ForegroundInfo =
        ForegroundInfo(NOTE_ID, notification(done, total), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)

    override suspend fun getForegroundInfo(): ForegroundInfo = foregroundInfo(0, 0)
}

/** 작업 기록(runs)에 남길 말. 안드로이드에 기대지 않아 단위 시험으로 본다 */
object StopNote {
    /** 밤 정리의 runs.note */
    const val NIGHT_NOTE = "FGS 없음(조각 실행)"
    /** 밤 정리가 시간 초과로 멈췄을 때 — FGS 없는 일반 작업은 약 10분 뒤 멈추는 것이 정상이다 */
    const val NIGHT_SLICE_END = "10분 조각 끝, 다음 주기에 이어 함"
    /** WorkInfo.STOP_REASON_TIMEOUT */
    const val TIMEOUT = 3

    // WorkInfo.STOP_REASON_* (= JobParameters 값)
    private val STOP = mapOf(1 to "앱이 취소", 2 to "다른 작업에 밀림", 3 to "시간 초과", 4 to "기기 상태",
        5 to "배터리 부족", 6 to "충전 끊김", 7 to "네트워크", 8 to "기기 사용 중", 9 to "저장 공간 부족",
        10 to "실행 할당량 초과", 11 to "백그라운드 제한", 12 to "앱 대기 버킷", 13 to "사용자가 멈춤",
        14 to "시스템 처리", 15 to "앱 실행 예측 변경")

    /** 시스템이 작업을 멈췄을 때 runs.stop */
    fun of(mode: String, stopReason: Int): String =
        if (mode == "night" && stopReason == TIMEOUT) NIGHT_SLICE_END
        else "시스템이 멈춤: ${STOP[stopReason] ?: stopReason}"
}
