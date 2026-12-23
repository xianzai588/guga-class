package app.guga.watch

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException

class UpdatesTest {
    private fun release(tag: String, vararg files: String, pre: Boolean = false) = JSONObject()
        .put("tag_name", tag).put("prerelease", pre)
        .put("assets", JSONArray(files.map { JSONObject().put("name", it).put("browser_download_url", "https://x/$tag/$it") }))
    private fun pick(vararg r: JSONObject) = Updates.pick(JSONArray(r.toList()).toString())

    @Test fun 只认附带手表版的正式版并取最高版本() {
        val watch = "guga-watch.json"
        val found = pick(
            release("v2.9.0", watch), release("v2.10.0", watch, "guga-watch-1.1.0.apk"),
            release("v3.0.0", "guga-3.0.0-full-arm64.apk"), // 没附手表版
            release("v3.1.0-beta.1", watch), release("v3.2.0", watch, pre = true), release("adapter-stable-v1", watch))
        assertEquals("https://x/v2.10.0/guga-watch.json", found!![watch])
        assertNull(pick(release("v1.0.0", "guga-1.0.0-1-full-arm64.apk")))
        assertNull(Updates.pick("[]"))
    }

    @Test fun 更新清单对上安装包的下载地址() {
        val json = """{"version":"1.1.0","code":2,"apk":"guga-watch-1.1.0.apk","size":9,"sha256":"AB","notes":["一","二"]}"""
        val info = Updates.parse(json, mapOf("guga-watch-1.1.0.apk" to "https://x/a.apk"))
        assertEquals(listOf("一", "二"), info.notes)
        assertEquals("https://x/a.apk", info.url)
        assertEquals("ab", info.sha256)
        assertThrows(IOException::class.java) { Updates.parse(json, emptyMap()) }
    }

    @Test fun 更新内容每行一条且放得下一行() {
        val lines = File("src/main/res/raw/whatsnew.txt").readLines().filter(String::isNotBlank)
        assertTrue(lines.isNotEmpty())
        for (line in lines) assertTrue("「$line」超过 12 个字，手表上一行放不下", line.length <= 12)
    }
}
