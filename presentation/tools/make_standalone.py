#!/usr/bin/env python3
"""Turn the DriverOS pages into standalone files that open with a double-click.

Usage: python3 tools/make_standalone.py <source_dir> [repo_dir]

<source_dir> holds the original pages (driveros-ai.html, driveros-pitch.html,
driveros-pitch-fa.html, driveros-pitch-v1.html, data.json). The script:
  * adds a proper <!doctype html>, charset and viewport,
  * copies Google Fonts and the JS libraries (three.js, GSAP) into assets/,
  * points "open dashboard" links at the local dashboard,
  * bundles the driver data as data.js so the dashboard works from file://,
  * saves dashboard decisions in the browser (localStorage) only.
"""
import hashlib, json, os, re, shutil, sys, urllib.request

SRC = sys.argv[1]
REPO = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), '..'))
UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'
KEEP_SUBSETS = {'latin', 'latin-ext', 'arabic'}
VENDOR_DIR = os.environ.get('VENDOR_DIR')  # optional folder with already-downloaded libs

PAGES = {  # source file -> (repo path, lang, dir)
    'driveros-ai.html': ('dashboard.html', 'en', 'ltr'),
    'driveros-pitch.html': ('pitch/en.html', 'en', 'ltr'),
    'driveros-pitch-fa.html': ('pitch/fa.html', 'fa', 'rtl'),
    'driveros-pitch-v1.html': ('pitch/v1.html', 'en', 'ltr'),
}
LIBS = {
    'https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js': 'three.min.js',
    'https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js': 'gsap.min.js',
    'https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/ScrollTrigger.min.js': 'ScrollTrigger.min.js',
}
DASH_URL = 'https://claude.ai/artifact/6UnGan3XqmqucH3QafCizW'


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': UA}), timeout=60).read()


def vendor_fonts(css_url):
    """Download a Google Fonts stylesheet + its woff2 files; return local css name."""
    name = 'fonts-' + hashlib.sha1(css_url.encode()).hexdigest()[:8] + '.css'
    out_css = os.path.join(REPO, 'assets', 'fonts', name)
    if os.path.exists(out_css):
        return name
    css = get(css_url.replace('&amp;', '&')).decode()
    blocks = re.findall(r'/\* ([\w-]+) \*/\s*(@font-face\s*{[^}]*})', css)
    kept = []
    for subset, block in blocks:
        if subset not in KEEP_SUBSETS:
            continue
        url = re.search(r'url\((https://[^)]+)\)', block).group(1)
        fn = hashlib.sha1(url.encode()).hexdigest()[:12] + '.woff2'
        path = os.path.join(REPO, 'assets', 'fonts', fn)
        if not os.path.exists(path):
            open(path, 'wb').write(get(url))
        kept.append(f'/* {subset} */\n' + block.replace(url, fn))
    open(out_css, 'w').write('\n'.join(kept) + '\n')
    return name


def standalone(html, lang, direction, depth):
    up = '../' * depth
    html = re.sub(r'<meta name="claude:[^>]*>\n?', '', html)
    html = re.sub(r'<link rel="preconnect"[^>]*>\n?', '', html)
    for m in set(re.findall(r'href="(https://fonts\.googleapis\.com/css2[^"]+)"', html)):
        html = html.replace(m, f'{up}assets/fonts/{vendor_fonts(m)}')
    for url, fn in LIBS.items():
        html = html.replace(url, f'{up}assets/vendor/{fn}')
    html = html.replace(DASH_URL, f'{up}dashboard.html')
    head = (f'<!doctype html>\n<html lang="{lang}">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n')
    if html.lstrip().lower().startswith('<!doctype'):
        return html  # page already has its own document skeleton
    return head + html.lstrip() + '\n</html>\n'


def patch_dashboard(html):
    html, n = re.subn(r"const r=await fetch\('data\.json'\).*?D=JSON\.parse\((?:txt|new TextDecoder\(\)\.decode\(await new Blob\(parts\)\.arrayBuffer\(\)\))\);",
                      lambda m: 'D=window.DRIVEROS_DATA;if(!D)throw new Error("data.js missing");', html, count=1, flags=re.S)
    assert n == 1, 'dashboard data loader not found'
    # drop the claude.ai shared-database block: decisions stay in this browser
    s = re.search(r'\(async\(\)=>\{\s*try\{\s*if\(!window\.claude', html).start()
    e = html.index('})();', s) + len('})();')
    html = html[:s] + html[e:]
    html = html.replace('<script>', '<script src="data.js"></script>\n<script>', 1)
    return html


def main():
    os.makedirs(os.path.join(REPO, 'assets', 'fonts'), exist_ok=True)
    os.makedirs(os.path.join(REPO, 'assets', 'vendor'), exist_ok=True)
    os.makedirs(os.path.join(REPO, 'pitch'), exist_ok=True)
    for url, fn in LIBS.items():
        dst = os.path.join(REPO, 'assets', 'vendor', fn)
        if not os.path.exists(dst):
            if VENDOR_DIR:
                shutil.copy(os.path.join(VENDOR_DIR, fn), dst)
            else:
                open(dst, 'wb').write(get(url))
    for src, (dst, lang, direction) in PAGES.items():
        html = open(os.path.join(SRC, src), encoding='utf-8').read()
        if src == 'driveros-ai.html':
            html = patch_dashboard(html)
        out = standalone(html, lang, direction, dst.count('/'))
        open(os.path.join(REPO, dst), 'w', encoding='utf-8').write(out)
        print('wrote', dst)
    data = json.load(open(os.path.join(SRC, 'data.json'), encoding='utf-8'))
    with open(os.path.join(REPO, 'data.js'), 'w', encoding='utf-8') as f:
        f.write('window.DRIVEROS_DATA=' + json.dumps(data, ensure_ascii=False, separators=(',', ':')) + ';\n')
    print('wrote data.js')


if __name__ == '__main__':
    main()
