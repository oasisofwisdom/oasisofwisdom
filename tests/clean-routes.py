"""Read-only local URL, alias and sitemap checks."""
from pathlib import Path
from html.parser import HTMLParser
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET
root=Path(__file__).resolve().parents[1]
host='https://www.oowbc.com.ng/'
count=0
class Links(HTMLParser):
    def __init__(self, page):
        super().__init__();self.page=page
    def handle_starttag(self,tag,attrs):
        global count
        for k,v in attrs:
            if k not in ('href','src','srcset','poster') or not v:continue
            for val in ([x.strip().split()[0] for x in v.split(',')] if k=='srcset' else [v]):
                u=urlsplit(urljoin(host+self.page.relative_to(root).as_posix(),val))
                if u.netloc!='www.oowbc.com.ng':continue
                target=root/u.path.lstrip('/')
                if target.is_dir():target=target/'index.html'
                assert target.is_file(), (self.page,val,target)
                count+=1
originals=[p for p in root.glob('*.html') if p.name not in {'index.html','404.html','backup-recovery.html'}]+list((root/'posts').glob('*.html'))
for page in root.rglob('*.html'):Links(page).feed(page.read_text())
for source in originals:assert (source.with_suffix('')/'index.html').read_bytes()==source.read_bytes(),source
for loc in ET.parse(root/'sitemap.xml').getroot():
    url=loc[0].text;assert url.endswith('/') and '.html' not in url
    fp=root/urlsplit(url).path.lstrip('/')/'index.html';assert fp.exists()
    assert f'rel="canonical" href="{url}"' in fp.read_text(),url
for slug in ['first-timer','member-update','youth-update']:
    assert (root/slug/'index.html').exists()
    assert (root/'assets'/f'qr-{slug}-clean.png').stat().st_size>100
    assert f'www.oowbc.com.ng/{slug}/' in (root/'qr-cards/index.html').read_text()
assert 'data-form="youth-update"' in (root/'youth-update/index.html').read_text()
assert 'https://www.oowbc.com.ng/reset-password.html' in (root/'assets/password-recovery.js').read_text()
assert 'noindex,nofollow' in (root/'reset-password/index.html').read_text()
print(f'{len(originals)+1} clean pages, {count} local HTML references, canonical sitemap, QR labels and recovery callback checked.')
