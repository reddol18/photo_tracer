package com.reddol18.photo_tracer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** 분석 결과 지우기(#42): 무엇을 지우고 무엇을 남기나 */
class WipeTest {
    @Test fun `runs와 내부 테이블만 남기고 모두 비운다`() {
        val all = listOf("android_metadata", "photos", "vectors", "faces", "people", "face_marks", "segments", "runs", "sqlite_sequence")
        assertEquals(listOf("face_marks", "faces", "people", "photos", "segments", "vectors"), Wipe.tablesToClear(all))
    }

    @Test fun `앞으로 생길 분석 테이블도 비운다`() {
        assertEquals(listOf("new_table"), Wipe.tablesToClear(listOf("runs", "new_table")))
    }

    @Test fun `묶기 기록과 구간 지문은 지우고 판 번호는 남긴다`() {
        assertEquals(setOf("full_at", "full_faces", "full_ms", "added", "added_at"),
            Wipe.prefKeysToRemove("clusters", listOf("gen", "full_at", "full_faces", "full_ms", "added", "added_at")))
        assertEquals(setOf("sig"), Wipe.prefKeysToRemove("segments", listOf("gen", "sig")))
    }

    @Test fun `검색은 인물 풀이 기억만 지우고 성별과 안내 봄은 남긴다`() {
        assertEquals(setOf("딸|1,2", "엄마|"), Wipe.prefKeysToRemove("search_picks", listOf("gender", "hint_seen", "딸|1,2", "엄마|")))
    }

    @Test fun `앱 설정 prefs는 건드리지 않는다`() {
        assertEquals(emptySet<String>(), Wipe.prefKeysToRemove("settings", listOf("night", "who_rule")))
        assertFalse("settings" in Wipe.PREF_FILES)
    }

    @Test fun `화면 설정은 최근 검색어만 지우고 색·모드·처음 안내·얼굴 보기는 남긴다`() {
        assertEquals(setOf("recent"), Wipe.prefKeysToRemove("ui", listOf("accent", "mode", "onboarded", "faces", "recent")))
        assertEquals(emptySet<String>(), Wipe.prefKeysToRemove("ui", listOf("accent", "mode", "onboarded", "faces")))
        assertTrue("ui" in Wipe.PREF_FILES)
    }

    @Test fun `앱 폴더의 분석 결과 파일만 지운다`() {
        for (n in listOf("fake_scores.csv", "who_found.csv", "small_eval.csv", "debug_crops", "face_crops", "query_vectors_123.json"))
            assertTrue(n, Wipe.isAnalysisFile(n))
        for (n in listOf("queries_private.txt", "search_eval.txt", "models", "notes.json"))
            assertFalse(n, Wipe.isAnalysisFile(n))
    }
}
