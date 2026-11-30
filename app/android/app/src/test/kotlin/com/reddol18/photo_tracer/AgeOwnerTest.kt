package com.reddol18.photo_tracer

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** 나이 기간의 주인은 인물 조건도 된다(#38), 기간 시트 연도 카드의 사진 수 범위. id는 시험용 가짜 값이다. */
class AgeOwnerTest {
    private val 딸 = AgeOwner.Who("딸", setOf(2L))
    private val 아빠 = AgeOwner.Who("아빠", setOf(1L))

    /** search의 인물 조건 만들기와 같은 순서: 주인 고르기 → 낱말 조건에 더하기 */
    private fun groups(words: List<AgeOwner.Who>, picked: AgeOwner.Who?, born: List<AgeOwner.Who>): List<AgeOwner.Who> {
        val inQuery = words.firstOrNull() // 시험에서는 검색어 속 첫 인물이 나이 주인
        return AgeOwner.groups(words, AgeOwner.pick(inQuery, picked, born))
    }

    @Test fun 나이만_치고_주인을_고르면_그_사람_낱말이_있는_것과_같다() {
        val typed = groups(listOf(딸), null, listOf(딸, 아빠)) // "딸 30대 때"
        val picked = groups(emptyList(), 딸, listOf(딸, 아빠)) // "30대" + @나이 = 딸
        assertEquals(listOf(딸), typed)
        assertEquals(typed, picked)
    }

    @Test fun 생년_있는_인물이_하나뿐이면_그_사람으로_거른다() {
        assertEquals(listOf(딸), groups(emptyList(), null, listOf(딸)))
    }

    @Test fun 주인을_못_정하면_인물로_거르지_않는다() {
        assertNull(AgeOwner.pick(null, null, listOf(딸, 아빠)))
        assertEquals(emptyList<AgeOwner.Who>(), groups(emptyList(), null, listOf(딸, 아빠)))
    }

    @Test fun 다른_인물과_함께면_주인을_더한다() {
        // "아빠 30대" + 나이 주인 딸(칩에서 고름): 아빠와 딸이 함께 나온 사진 중 딸 30대
        assertEquals(listOf(아빠, 딸), AgeOwner.groups(listOf(아빠), 딸))
    }

    @Test fun 홈_연도_카드는_순간에_든_사진만_센다() {
        val moments = Moments.yearsSql("moments")
        assertTrue(moments.contains("segment IS NOT NULL"))
        for (s in listOf(null, "all")) assertFalse(Moments.yearsSql(s).contains("segment"))
    }
}
