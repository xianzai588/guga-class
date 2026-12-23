package app.guga.watch

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime

class ScheduleTest {
    private val json = File("src/test/resources/sample.json").readText()
    private val s = Schedule(json)
    private fun at(t: String) = LocalDateTime.parse("2026-12-$t")

    @Test fun 课前上课中和下课后() {
        val before = s.moment(at("23T09:46")) as Moment.Before
        assertEquals("教三 402", before.course.place)
        assertEquals(14, before.wait)
        val during = s.moment(at("23T11:15")) as Moment.During
        assertEquals(25, during.left)
        assertEquals("大学英语", during.next!!.name)
        assertEquals(.75f, during.progress, .001f)
        // 下课那一分钟就算下课。
        assertTrue(s.moment(at("23T11:40")) is Moment.Before)
        val free = s.moment(at("23T20:00")) as Moment.Free
        assertTrue(free.hadClass)
        assertEquals(LocalDate.parse("2026-12-24"), free.next!!.first)
    }

    @Test fun 没有钟点的课只列出不参与倒数() {
        val day = s.on(LocalDate.parse("2026-12-25"))
        assertEquals(listOf("有时间", "没时间"), day.map { it.name })
        assertTrue(s.moment(at("25T12:00")) is Moment.Free)
    }

    @Test fun 周次与考试() {
        assertEquals(17, s.week(LocalDate.parse("2026-12-23")))
        assertNull(s.week(LocalDate.parse("2026-08-01")))
        assertNull(s.week(LocalDate.parse("2027-06-01")))
        assertEquals(listOf(6, 8), s.upcomingExams(at("23T12:00")).map { it.second })
        assertEquals(listOf("大学英语"), s.upcomingExams(at("29T11:00")).map { it.first.name })
    }

    @Test fun 提醒能找回那节课() {
        assertEquals("教三 402", s.courseOf(s.reminders.first())!!.place)
    }

    @Test fun 像素小咕嘎和手机端一致() {
        val dart = File("../../lib/features/ai/mascot.dart").readText()
        val rows = Regex("'([.\\w]{11})'").findAll(dart.substringAfter("const _half = [").substringBefore("];")).map { it.groupValues[1] }.toList()
        assertEquals(rows, Pet.half)
        fun face(text: String) = Regex("(\\d+): '(\\w{11})'").findAll(text).associate { it.groupValues[1].toInt() to it.groupValues[2] }
        assertEquals(face(dart.substringAfter("const _happyFace = {").substringBefore("};")), Pet.happy)
        assertEquals(face(dart.substringAfter("const _blinkFace = {").substringBefore("};")), Pet.blink)
        assertEquals(face(dart.substringAfter("PetMood.sleep: {").substringBefore("}")), Pet.sleep)
        assertEquals(face(dart.substringAfter("PetMood.work: {").substringBefore("}")), Pet.work)
        val colors = Regex("'(\\w)': Color\\(0x(\\w{8})\\)").findAll(dart).associate { it.groupValues[1][0] to it.groupValues[2].toLong(16).toInt() }
        assertEquals(colors, Pet.palette)
    }
}
