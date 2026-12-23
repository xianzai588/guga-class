package app.guga.watch

import com.google.zxing.common.BitMatrix
import com.google.zxing.qrcode.decoder.Decoder
import org.junit.Assert.assertEquals
import org.junit.Test

class SiteCodeTest {
    @Test fun 二维码解出来就是官网下载区() {
        val cells = BitMatrix(SiteCode.SIZE)
        for (y in 0 until SiteCode.SIZE) for (x in 0 until SiteCode.SIZE) if (SiteCode.dark(x, y)) cells.set(x, y)
        assertEquals(SiteCode.URL, Decoder().decode(cells).text)
    }
}
