package com.reddol18.photo_tracer

import org.junit.Assert.assertEquals
import org.junit.Test

/** 작업 기록 문구(#41): 밤 정리는 FGS 없이 돌아 10분 시간 초과가 정상적인 조각 끝이다 */
class StopNoteTest {
    @Test fun `밤 정리가 시간 초과로 멈추면 조각 끝`() {
        assertEquals("10분 조각 끝, 다음 주기에 이어 함", StopNote.of("night", 3))
    }

    @Test fun `밤 정리의 다른 이유는 그대로`() {
        assertEquals("시스템이 멈춤: 충전 끊김", StopNote.of("night", 6))
        assertEquals("시스템이 멈춤: 앱이 취소", StopNote.of("night", 1))
    }

    @Test fun `지금 시작의 시간 초과는 시스템이 멈춤`() {
        assertEquals("시스템이 멈춤: 시간 초과", StopNote.of("now", 3))
        assertEquals("시스템이 멈춤: 시간 초과", StopNote.of("scan", 3))
    }

    @Test fun `모르는 이유는 숫자로`() {
        assertEquals("시스템이 멈춤: 99", StopNote.of("night", 99))
    }

    @Test fun `밤 정리 기록 문구`() {
        assertEquals("FGS 없음(조각 실행)", StopNote.NIGHT_NOTE)
        assertEquals("FGS 없음(조각 실행)", StopNote.note("night"))
    }

    @Test fun `지금 시작과 목록 읽기도 포그라운드 서비스 없이 돈다고 기록`() {
        assertEquals("FGS 없음(지금 시작)", StopNote.note("now"))
        assertEquals("FGS 없음(지금 시작)", StopNote.note("scan"))
        // 예전 기록 문구(FGS로 올렸을 때)는 더 나오지 않는다
        for (m in listOf("night", "now", "scan")) assertEquals(false, StopNote.note(m).contains("dataSync"))
    }
}
