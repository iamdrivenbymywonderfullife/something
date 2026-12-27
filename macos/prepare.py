"""Assemble offline macOS resources from the two published galleries, using Python 3 only."""
from pathlib import Path
import json, re, shutil, struct, sys, zlib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
NAMES = ['正常选择', '文本选择', '链接选择', '张开手掌', '不可用', '快捷菜单',
         '拖放拷贝', '精确选择', '竖排文字', '拖放链接', '斜向↖↘', '抓取移动',
         '上下调整', '左右调整', '斜向↗↙']


def read_animation(path):
    data = path.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(path)
    pos, times, count, width, height = 8, [], None, 0, 0
    while pos + 12 <= len(data):
        n, tag = struct.unpack_from('>I4s', data, pos)
        part = data[pos + 8:pos + 8 + n]
        crc = struct.unpack_from('>I', data, pos + 8 + n)[0]
        if zlib.crc32(tag + part) != crc:
            raise ValueError('Bad PNG chunk in ' + path.name)
        if tag == b'IHDR':
            width, height = struct.unpack_from('>II', part)
        elif tag == b'acTL':
            count, loops = struct.unpack('>II', part)
            if loops != 0 or count < 2:
                raise ValueError(path)
        elif tag == b'fcTL':
            numerator, denominator = struct.unpack_from('>HH', part, 20)
            times.append(round(1000 * numerator / (denominator or 100)))
        pos += 12 + n
        if tag == b'IEND':
            break
    if pos != len(data) or count != len(times) or min(times) < 1 or not (0 < width <= 1024 and 0 < height <= 1024):
        raise ValueError(path)
    return width, height, times


def prepare(dest):
    art = dest / 'Art'
    art.mkdir(parents=True, exist_ok=True)
    catalog = {}
    total = 0
    for family, prefix, count in [('bear', 'B', 88), ('lulu', 'L', 113)]:
        text = (ROOT / family / 'index.html').read_text('utf-8')
        raw = json.loads(text.split('<script id="data" type="application/json">')[1].split('</script>')[0])
        items, steps = [], []
        if len(raw['steps']) != len(NAMES) or len(raw['items']) != count:
            raise ValueError('Incomplete gallery')
        for item in raw['items']:
            ident = item['id']
            if not re.fullmatch(prefix + r'[0-9]{3}', ident):
                raise ValueError(ident)
            source = ROOT / 'large' / (ident + '.png')
            w, h, times = read_animation(source)
            if len(times) != item['n'] or sum(times) != item['ms']:
                raise ValueError('Wrong frame timing for ' + ident)
            row = {k: item[k] for k in ('id', 'title', 'terms', 'tag', 'words', 'source', 'page')}
            row.update(width=w, height=h, times=times)
            items.append(row)
            total += len(times)
            shutil.copyfile(source, art / source.name)
        ids = {a['id'] for a in items}
        if len(ids) != count:
            raise ValueError('Duplicate IDs')
        resize = {10: 'SizeNWSE', 12: 'SizeNS', 13: 'SizeWE', 14: 'SizeNESW'}
        for i, s in enumerate(raw['steps']):
            if s['n'] != f'{i + 1:02d}' or (i in resize and s['win'] != resize[i]):
                raise ValueError('Unexpected slot order')
            if not set([s['pick']] + s['options']).issubset(ids):
                raise ValueError('Invalid choice')
            steps.append(dict(id=i, name=NAMES[i], original=s['name'], pick=s['pick'],
                              options=s['options'], hot=s['hot']))
            if family == 'lulu':
                for variant in ('orange', 'candy'):
                    icon = HERE / 'Tips' / variant / ('%02d.png' % (i + 1))
                    out = dest / 'Tips' / variant / icon.name
                    out.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(icon, out)
        catalog[family] = dict(title=raw['title'], role=family, items=items, steps=steps)
        shutil.copyfile(ROOT / family / 'sources.csv', dest / (family + '-sources.csv'))
    if total != 4054:
        raise ValueError('Unexpected frame count')
    (dest / 'catalog.json').write_text(json.dumps(catalog, ensure_ascii=False, separators=(',', ':')), 'utf-8')
    shutil.copyfile(HERE / 'Pointer.icns', dest / 'Pointer.icns')
    shutil.copyfile(HERE / 'Header.png', dest / 'Header.png')
    print('Verified 201 APNG clips /', total, 'frames / 30 pointer images')


if __name__ == '__main__':
    prepare(Path(sys.argv[1]) if len(sys.argv) == 2 else HERE / 'build' / 'Resources')
