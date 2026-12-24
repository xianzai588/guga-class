package app.guga.watch

/** 官网下载区的二维码。网址不变，图样直接写在这里，不为它带一个生成库；改网址要一起换，SiteCodeTest 会解码核对。 */
object SiteCode {
    const val URL = "https://zhouwu97.github.io/guga-class/#download"
    const val SIZE = 29

    /** 每行一个数，第 28 位是最左边的格子，1 为黑。 */
    val rows = intArrayOf(
        0x1fde8c7f, 0x10435e41, 0x174ad75d, 0x1746cc5d, 0x1747d65d, 0x104ac041,
        0x1fd5557f, 0x00198700, 0x1b493841, 0x17046eb6, 0x1fd9ed14, 0x18004999,
        0x14dd1241, 0x0635fcff, 0x16f1eb65, 0x109c71e5, 0x075fa7a8, 0x1b08a796,
        0x194e22b9, 0x1f81908c, 0x1a7d5bfe, 0x001a3518, 0x1fcab358, 0x104c5b12,
        0x175133f8, 0x17567201, 0x17496137, 0x105860cd, 0x1fd5a168,
    )

    fun dark(x: Int, y: Int) = rows[y] shr (SIZE - 1 - x) and 1 == 1
}
