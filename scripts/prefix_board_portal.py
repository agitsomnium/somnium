"""Mount the existing classroom build below the public homepage's /board/ route."""
import html
import re
import sys
from pathlib import Path


def mount(root):
    config = root / 'runtime-config.json'
    if not config.is_file():
        raise FileNotFoundError(config)
    headers = (root / '_headers').read_text()
    csp = next(line.split(': ', 1)[1] for line in headers.splitlines()
               if line.strip().startswith('Content-Security-Policy: '))
    csp = csp.replace("; frame-ancestors 'none'", "")
    meta = '<meta name="robots" content="noindex,nofollow,noarchive">'
    meta += '<meta http-equiv="Content-Security-Policy" content="' + html.escape(csp, quote=True) + '">'
    root_urls = re.compile(r'((?:href|src)=["\'])/(?!/)')
    for page in root.rglob('*.html'):
        text = root_urls.sub(r'\1/board/', page.read_text())
        text = text.replace('<head>', '<head>' + meta, 1)
        if page == root / 'index.html':
            text = re.sub(r'<div class="intro welcome-intro">.*?</div>', '', text, count=1, flags=re.S)
        page.write_text(text)
    for name in ('app.js', 'guide-catalog.js'):
        js = root / name
        js.write_text(js.read_text().replace('"/runtime-config.json"', '"/board/runtime-config.json"'))


if __name__ == '__main__':
    mount(Path(sys.argv[1]))
