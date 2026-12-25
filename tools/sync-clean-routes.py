#!/usr/bin/env python3
"""Keep directory-style pages aligned with their compatible original HTML files.
Run after editing public HTML, from any working directory.
Does not change protected backup recovery or the GitHub Pages 404 handler.
"""
from pathlib import Path
root=Path(__file__).resolve().parents[1]
originals=[p for p in root.glob('*.html') if p.name not in {'index.html','404.html','backup-recovery.html'}]+list((root/'posts').glob('*.html'))
for source in originals:
    dest=source.with_suffix('')/'index.html'
    dest.parent.mkdir(exist_ok=True)
    dest.write_text(source.read_text())
youth=root/'youth-update'/'index.html'
youth.parent.mkdir(exist_ok=True)
youth.write_text((root/'form.html').read_text().replace('data-page="form"','data-page="form" data-form="youth-update"').replace('https://www.oowbc.com.ng/form/','https://www.oowbc.com.ng/youth-update/'))
print(f'Synchronised {len(originals)+1} clean URL pages.')
