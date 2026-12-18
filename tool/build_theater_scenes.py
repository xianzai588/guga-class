"""生成官网「交互预览」手机里的画面。

输入：模拟器上截的当前版 App 截图（1080 宽，含底栏），放在一个目录里，
命名为 {today,week,ai,settings}-{light,dark}.png；课表、设置页另要一张把「下一节」拖进底栏后截的
{week,settings}-{light,dark}-folded.png，用来补出胶囊底下那一段真实内容。
输出：
  site/assets/theater/<name>.webp  540 宽、抹掉底栏和「正在上课」胶囊的画面（网页上的底栏是实时画的）
  site/assets/theater/scenes.js    每张画面底部一条的内联图（data URL），给液态玻璃折射取样用；
                                   内联是为了直接双击打开 index.html（file://）时 WebGL 也能读到像素。
用法：python tool/build_theater_scenes.py <截图目录>
"""
import base64
import io
import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'site' / 'assets' / 'theater'
WIDTH = 540
# 1080 宽截图里底栏顶在 2140 左右；课表、设置页底栏上方 10dp 还有「正在上课」胶囊（50dp），
# 要从更高处开始抹。今天页和 AI 页没有胶囊。
CLEAN_FROM = {'today': 2088, 'ai': 2088, 'week': 1965, 'settings': 1965}
# 网页上底栏往下滚会收起、「下一节」落进底栏，胶囊原来那块就露出来了：
# 从收起后的截图里取 1960～2137 这段补上（上面状态栏时间等仍用原图，各页保持一致），再从 2137（底栏顶边）起抹掉。
FOLDED_FROM, FOLDED_CLEAN = 1960, 2137
STRIP = 300  # 底部取样条高度（540 宽下的像素），覆盖底栏外扩 48dp 的范围


def transitions(img, y):
    row = [img.getpixel((x, y)) for x in range(0, img.width, 2)]
    return sum(1 for a, b in zip(row, row[1:]) if sum(abs(p - q) for p, q in zip(a, b)) > 36)


def clean(path, start):
    img = Image.open(path).convert('RGB')
    folded = path.with_name(path.stem + '-folded.png')
    if folded.exists():
        band = Image.open(folded).convert('RGB').crop((0, FOLDED_FROM, img.width, FOLDED_CLEAN))
        img.paste(band, (0, FOLDED_FROM))
        start = FOLDED_CLEAN
    # 找一行最「空」的往下铺：颜色变化少，而且大多是这一段最常见的底色（课表不会挑到整行灰色的横格线，
    # 设置页不会挑到带图标、文字的行）。
    lo = FOLDED_FROM if folded.exists() else start - 120
    rows = range(lo, start - 1)
    counts = {}
    for y in rows[::4]:
        for x in range(0, img.width, 8):
            p = img.getpixel((x, y))
            counts[p] = counts.get(p, 0) + 1
    bg = max(counts, key=counts.get)

    def off_bg(y):
        px = [img.getpixel((x, y)) for x in range(0, img.width, 4)]
        return sum(1 for p in px if sum(abs(a - b) for a, b in zip(p, bg)) > 24) / len(px)

    best = min(rows, key=lambda y: (transitions(img, y) + 60 * off_bg(y), -y))
    row = img.crop((0, best, img.width, best + 1))
    for y in range(start, img.height):
        img.paste(row, (0, y))
    return img.resize((WIDTH, round(img.height * WIDTH / img.width)), Image.LANCZOS)


def main(src):
    OUT.mkdir(parents=True, exist_ok=True)
    scenes = {}
    for tab in ('today', 'week', 'ai', 'settings'):
        for mode in ('light', 'dark'):
            name = f'{tab}-{mode}'
            img = clean(Path(src) / f'{name}.png', CLEAN_FROM[tab])
            img.save(OUT / f'{name}.webp', 'WEBP', quality=85, method=6)
            top = img.height - STRIP
            buf = io.BytesIO()
            img.crop((0, top, WIDTH, img.height)).save(buf, 'JPEG', quality=90)
            scenes[f'./assets/theater/{name}.webp'] = {
                'src': 'data:image/jpeg;base64,' + base64.b64encode(buf.getvalue()).decode(),
                'top': top,
                'width': WIDTH,
            }
    (OUT / 'scenes.js').write_text(
        '// 由 tool/build_theater_scenes.py 生成，勿手改。\n'
        'window.GUGA_THEATER_SCENES = ' + json.dumps(scenes, ensure_ascii=False) + ';\n',
        encoding='utf-8',
    )


if __name__ == '__main__':
    main(sys.argv[1])
