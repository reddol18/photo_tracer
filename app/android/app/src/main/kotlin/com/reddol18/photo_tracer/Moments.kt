package com.reddol18.photo_tracer

import android.content.Context
import java.time.Instant
import java.time.ZoneId

/**
 * 빠른 이동 막대(#19)의 연·월 목차. starts는 목록 순서(최근 먼저)의 순간 start(ms).
 * 달이 바뀌는 곳마다 한 줄: 그 달 첫 순간이 목록의 몇 번째(offset)인지와 그 달 순간 수(n).
 * 목록이 최근 순이라 같은 달은 이어져 있다. 혹시 순서가 어긋나 같은 달이 다시 나오면 따로 한 줄(offset이 맞는 쪽을 지킨다).
 */
object MonthIndex {
    data class Month(val year: Int, val month: Int, val offset: Int, val n: Int)

    fun of(starts: List<Long>, zone: ZoneId = ZoneId.systemDefault()): List<Month> {
        val out = ArrayList<Month>()
        var key = -1
        var first = 0
        var y = 0
        var m = 0
        for ((i, s) in starts.withIndex()) {
            val d = Instant.ofEpochMilli(s).atZone(zone)
            val k = d.year * 12 + d.monthValue
            if (k != key) {
                if (key >= 0) out.add(Month(y, m, first, i - first))
                key = k; first = i; y = d.year; m = d.monthValue
            }
        }
        if (key >= 0) out.add(Month(y, m, first, starts.size - first))
        return out
    }
}

/** 검색 결과 칸 확인(#37)의 순수한 부분: 인물 검색 칸(사진 ids)에서 남은 사진으로 장 수·표지를 다시 정한다 */
object MomentCheck {
    /** 남은 사진이 없으면 null(칸이 사라짐). 표지가 남았으면 그대로, 지워졌으면 남은 것 중 첫 장 */
    fun ofIds(ids: List<Long>, alive: Set<Long>, cover: Long?): Map<String, Any?>? {
        val left = ids.filter { it in alive }
        if (left.isEmpty()) return null
        return mapOf("n" to left.size, "cover" to (if (cover != null && cover in alive) cover else left.first()), "ids" to left)
    }
}

/**
 * 홈 화면용: 시간 구간(segments)을 '순간'으로 보여 준다. 구간은 갤러리를 읽자마자 생기므로 밤 정리 전에도 볼 수 있다.
 * 인물을 고르면 그 인물이 나온 순간만, 표지도 그 인물 사진으로.
 * 그리고 '이 사람 맞나요?' 확인 목록(확인 필요 얼굴)을 준다.
 */
class Moments(ctx: Context) {
    private val db = Db.get(ctx)

    companion object {
        /** 인물 ?1의 얼굴: 찾음 또는 직접 고름, '아니에요'라고 한 얼굴은 뺀다 (Who.photos와 같은 기준) */
        private const val MINE = """(f.who = ?1 OR EXISTS (SELECT 1 FROM face_marks m WHERE m.face_id = f.id AND m.person = ?1 AND m.ok = 1))
            AND NOT EXISTS (SELECT 1 FROM face_marks m WHERE m.face_id = f.id AND m.person = ?1 AND m.ok = 0)"""
        const val COVERS = 3

        /** years의 SQL(#38). scope "moments"면 구간에 든 사진만, 그 밖은 모든 사진 */
        fun yearsSql(scope: String?): String {
            val inMoments = if (scope == "moments") " AND segment IS NOT NULL" else ""
            return """SELECT CAST(strftime('%Y', COALESCE(taken_at, received_at) / 1000, 'unixepoch', 'localtime') AS INTEGER) y, COUNT(*)
                FROM photos WHERE COALESCE(taken_at, received_at) IS NOT NULL$inMoments GROUP BY y ORDER BY y DESC"""
        }
    }

    /**
     * 최근 순간부터 limit개. 각 순간: id, start, end(ms), n(장 수, 인물을 고르면 그 인물 사진 수), covers(사진 id), people(등록 인물 id)
     * span(#17 기간 거르기): 기간과 겹치는 순간만(Span.segmentSql). 걸리면 n·표지·순간 사진도 기간 안 날짜의 사진만이라
     *   해를 넘긴 여행도 '2023년'으로 거르면 2023년 사진만 보인다.
     */
    /**
     * 홈 목록의 SQL(LIMIT 없이): id, start, end, n을 최근 순으로. list와 monthIndex(#19)가 같은 문장을 써서
     * '몇 번째부터'가 목록과 정확히 맞는다. 바인딩 인자는 person(?1) 하나뿐.
     */
    private fun listSql(person: Long?, span: Span?): String = when {
        person == null && span == null -> "SELECT id, start, \"end\", n FROM segments ORDER BY start DESC"
        person == null -> """SELECT id, start, "end", c FROM (SELECT s.id, s.start, s."end",
            (SELECT COUNT(*) FROM photos p WHERE p.segment = s.id AND ${span!!.photoSql("p.")}) c
            FROM segments s WHERE ${span.segmentSql("s.")}) WHERE c > 0 ORDER BY start DESC"""
        else -> """SELECT s.id, s.start, s."end", COUNT(DISTINCT f.photo_id) FROM segments s
            JOIN photos p ON p.segment = s.id JOIN faces f ON f.photo_id = p.id
            WHERE $MINE${if (span != null) " AND ${span.segmentSql("s.")} AND ${span.photoSql("p.")}" else ""}
            GROUP BY s.id ORDER BY s.start DESC"""
    }

    /**
     * 빠른 이동 막대(#19): 지금 거르기(인물·기간)에서 연·월마다 목록의 몇 번째부터(offset)인지와 순간 수, 최근 달부터.
     * 달은 화면의 월 머리글과 같은 기준(순간의 start, 폰의 시간대).
     */
    fun monthIndex(person: Long?, span: Span? = null): List<Map<String, Any?>> {
        val starts = ArrayList<Long>()
        db.readableDatabase.rawQuery("SELECT start FROM (${listSql(person, span)}) ORDER BY start DESC", if (person == null) null else arrayOf(person.toString())).use {
            while (it.moveToNext()) starts.add(it.getLong(0))
        }
        return MonthIndex.of(starts).map { mapOf("year" to it.year, "month" to it.month, "offset" to it.offset, "n" to it.n) }
    }

    fun list(offset: Int, limit: Int, person: Long?, span: Span? = null): List<Map<String, Any?>> {
        val rows = ArrayList<LongArray>()
        val sql = "${listSql(person, span)} LIMIT $limit OFFSET $offset"
        db.readableDatabase.rawQuery(sql, if (person == null) null else arrayOf(person.toString())).use {
            while (it.moveToNext()) rows.add(longArrayOf(it.getLong(0), it.getLong(1), it.getLong(2), it.getLong(3)))
        }
        return rows.map { (id, start, end, n) ->
            mapOf("id" to id, "start" to start, "end" to end, "n" to n.toInt(), "covers" to photos(id, person, COVERS, span), "people" to people(id))
        }
    }

    /**
     * 사진이 있는 해와 그해 사진 수(#17 기간 시트), 최근 해부터. 날짜는 Span과 같은 기준(찍은 날, 없으면 받은 날), 폰의 시간대로.
     * scope(#38): "moments"면 구간(순간)에 든 사진만 — 홈 목록은 순간만 보이므로(파일 이름 날짜·날짜 없음·화면 캡처는 구간 밖).
     *   기간을 건 홈 순간 카드의 장 수(listSql: 그 구간 사진 중 기간 안 날짜의 것)를 해마다 더한 것과 같다.
     *   그 밖(null·"all")은 모든 사진 — 검색은 구간 밖 사진도 기간으로 찾는다(Search.periodItems).
     */
    fun years(scope: String? = null): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        db.readableDatabase.rawQuery(yearsSql(scope), null).use {
            while (it.moveToNext()) if (!it.isNull(0)) out.add(mapOf("year" to it.getInt(0), "n" to it.getInt(1)))
        }
        return out
    }

    /** 순간의 사진. 인물을 주면 그 인물이 나온 사진만. limit을 주면 표지용(실사 아닌 이미지는 뒤로, 대표 사진 먼저). span: 기간 안 날짜의 사진만 */
    fun photos(segment: Long, person: Long?, limit: Int? = null, span: Span? = null): List<Long> {
        val lim = if (limit == null) "" else "LIMIT $limit"
        val inSpan = if (span == null) "" else "AND ${span.photoSql("p.")}"
        val (sql, args) = if (person == null)
            "SELECT id FROM photos p WHERE segment = ?1 $inSpan ORDER BY ${if (limit != null) "COALESCE(fake, 0) > 0, is_rep DESC," else ""} taken_at $lim" to
                arrayOf(segment.toString())
        else
            """SELECT DISTINCT p.id FROM photos p JOIN faces f ON f.photo_id = p.id
               WHERE p.segment = ?2 AND $MINE $inSpan ORDER BY p.taken_at $lim""" to arrayOf(person.toString(), segment.toString())
        val out = ArrayList<Long>()
        db.readableDatabase.rawQuery(sql, args).use { while (it.moveToNext()) out.add(it.getLong(0)) }
        if (limit != null && person == null) out.sortBy { id -> taken(id) } // 표지는 고른 뒤 찍은 순서로
        return out
    }

    /**
     * 화면이 들고 있던 순간을 지금 구간 번호로 찾는다(#32). 스캔은 구간을 다시 만들며 번호를 0부터 다시 매겨서,
     * 옛 사진이 들어오거나 중간 구간이 사라지면 같은 번호가 다른 날의 순간이 된다.
     *   1) photo(그 순간에서 보던 사진: 표지)가 아직 구간에 있으면 그 구간
     *   2) 아니면(그 사진을 지움) start~end와 겹치는 구간 중 가장 이른 것
     *   3) 둘 다 안 주면 id 그대로(예전 호출). 찾지 못하면 null(빈 목록)
     */
    fun resolve(id: Long?, photo: Long?, start: Long?, end: Long?): Long? {
        val r = db.readableDatabase
        if (photo != null) {
            r.rawQuery("SELECT segment FROM photos WHERE id = ? AND segment IS NOT NULL", arrayOf(photo.toString())).use {
                if (it.moveToFirst()) return it.getLong(0)
            }
        }
        if (start != null) {
            r.rawQuery("SELECT id FROM segments WHERE start <= ? AND \"end\" >= ? ORDER BY start LIMIT 1",
                arrayOf((end ?: start).toString(), start.toString())).use {
                return if (it.moveToFirst()) it.getLong(0) else null
            }
        }
        return if (photo == null) id else null
    }

    /** ids 중 지금도 DB에 있는 사진(#37), 순서 그대로. 스캔이 지운 사진을 빼므로 DB에 없으면 지운 사진 */
    fun alive(ids: List<Long>): List<Long> {
        if (ids.isEmpty()) return emptyList()
        val have = HashSet<Long>()
        // SQLite 바인딩 인자 상한(999)을 넘지 않게 나눠 묻는다
        for (part in ids.distinct().chunked(500)) {
            db.readableDatabase.rawQuery("SELECT id FROM photos WHERE id IN (${part.joinToString(",") { "?" }})",
                part.map { it.toString() }.toTypedArray()).use { while (it.moveToNext()) have.add(it.getLong(0)) }
        }
        return ids.filter { it in have }
    }

    /**
     * 떠 있는 검색 결과의 칸들이 지금도 있는지(#37). 칸마다 {kind, id, cover, date, ids?}를 받아
     * 있으면 {n, cover, ids?}(지금 장 수·표지), 사라졌으면 null을 같은 순서로 돌려준다. 날짜는 그대로 둔다(#32의 옛 값 한계).
     *  - ids가 있는 칸(인물 검색): 그 사진 중 남은 것. 다 지웠으면 사라짐
     *  - 순간 칸: resolve(#32)로 지금 구간을 찾아 그 구간의 사진 수. 못 찾거나 0장이면 사라짐
     *  - 사진 한 장 칸: 그 사진이 남아 있나
     */
    fun check(items: List<Map<String, Any?>>): List<Map<String, Any?>?> = items.map { item ->
        val cover = (item["cover"] as? Number)?.toLong()
        @Suppress("UNCHECKED_CAST")
        val ids = (item["ids"] as? List<Number>)?.map { it.toLong() }
        when {
            ids != null -> MomentCheck.ofIds(ids, alive(ids).toSet(), cover)
            item["kind"] == "segment" -> {
                val seg = resolve((item["id"] as? Number)?.toLong(), cover, (item["date"] as? Number)?.toLong(), null)
                val n = if (seg == null) 0 else db.count("SELECT COUNT(*) FROM photos WHERE segment = ?", seg.toString())
                if (seg == null || n == 0) null
                else {
                    val still = cover != null && db.count("SELECT COUNT(*) FROM photos WHERE id = ? AND segment = ?", cover.toString(), seg.toString()) > 0
                    mapOf("n" to n, "cover" to (if (still) cover else photos(seg, null, 1).firstOrNull()))
                }
            }
            else -> if (cover != null && alive(listOf(cover)).isNotEmpty()) mapOf("n" to 1, "cover" to cover) else null
        }
    }

    private fun taken(id: Long): Long =
        db.readableDatabase.rawQuery("SELECT COALESCE(taken_at, 0) FROM photos WHERE id = ?", arrayOf(id.toString()))
            .use { if (it.moveToFirst()) it.getLong(0) else 0L }

    /** 순간에 나온 등록 인물, 많이 나온 순으로 4명까지 */
    private fun people(segment: Long): List<Long> {
        val out = ArrayList<Long>()
        db.readableDatabase.rawQuery("""SELECT f.who, COUNT(*) c FROM faces f JOIN photos p ON p.id = f.photo_id
                WHERE p.segment = ? AND f.who IS NOT NULL GROUP BY f.who ORDER BY c DESC LIMIT 4""", arrayOf(segment.toString())).use {
            while (it.moveToNext()) out.add(it.getLong(0))
        }
        return out
    }

    /**
     * '이 사람 맞나요?' 목록: 등록 인물과 닮았지만 확실하지 않은 얼굴(확인 필요), 닮은 정도가 높은 것부터.
     * 사용자가 이미 맞다·아니다 한 얼굴과 실사 아닌 이미지는 뺀다. total은 전체 수, items는 앞에서 limit개.
     */
    fun review(limit: Int): Map<String, Any?> {
        val where = """FROM faces f JOIN photos p ON p.id = f.photo_id
            WHERE f.maybe IS NOT NULL AND f.who IS NULL AND COALESCE(p.fake, 0) = 0
              AND NOT EXISTS (SELECT 1 FROM face_marks m WHERE m.face_id = f.id)"""
        val total = db.count("SELECT COUNT(*) $where")
        val items = ArrayList<Map<String, Any?>>()
        db.readableDatabase.rawQuery("""SELECT f.id, f.photo_id, f.maybe, f.who_sim, f.x, f.y, f.w, f.h, p.taken_at
                $where ORDER BY f.who_sim DESC LIMIT $limit""", null).use {
            while (it.moveToNext()) items.add(mapOf("face" to it.getLong(0), "photo" to it.getLong(1), "person" to it.getLong(2),
                "sim" to it.getDouble(3), "x" to it.getDouble(4), "y" to it.getDouble(5), "w" to it.getDouble(6), "h" to it.getDouble(7),
                "taken" to (if (it.isNull(8)) null else it.getLong(8))))
        }
        return mapOf("total" to total, "items" to items)
    }
}
