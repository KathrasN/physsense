#!/usr/bin/env python3
"""Makes server/worker.js: the template plus docs/PRIVACY_POLICY.md as a page."""
import html
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent
policy = (root / 'docs/PRIVACY_POLICY.md').read_text(encoding='utf-8')


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r'`([^`]+)`', r'<code>\1</code>', text)
    text = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', text)
    return re.sub(r'\[([^\]]+)\]\((https://[^)\s]+)\)', r'<a href="\2">\1</a>', text)


def convert(markdown):
    out = []
    open_list = None
    for block in re.split(r'\n\s*\n', markdown.strip()):
        for line in ([block] if block.startswith('>') else block.split('\n')):
            item = re.match(r'(-|\d+\.) (.*)', line)
            kind = item and ('ul' if item[1] == '-' else 'ol')
            if kind != open_list:
                if open_list:
                    out.append(f'</{open_list}>')
                if kind:
                    out.append(f'<{kind}>')
                open_list = kind
            if item:
                out.append(f'<li>{inline(item[2])}</li>')
            elif heading := re.match(r'(#+) (.*)', line):
                n = len(heading[1])
                out.append(f'<h{n}>{inline(heading[2])}</h{n}>')
            else:
                out.append(f'<p>{inline(line.lstrip("> "))}</p>')
    if open_list:
        out.append(f'</{open_list}>')
    return '\n'.join(out)


page = (
    '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<title>PhysSense privacy policy</title><style>'
    ':root{color-scheme:light dark}'
    'body{font:17px/1.55 system-ui,sans-serif;max-width:42rem;margin:0 auto;'
    'padding:2rem 1.25rem 4rem;overflow-wrap:anywhere}'
    'h1,h2,h3{line-height:1.2}h2{margin-top:2.2em}'
    '</style></head><body>' + convert(policy) + '</body></html>'
)
template = (root / 'server/worker.template.js').read_text(encoding='utf-8')
marker = "/* PRIVACY_PAGE */ ''"
assert template.count(marker) == 1
(root / 'server/worker.js').write_text(
    template.replace(marker, json.dumps(page, ensure_ascii=False)), encoding='utf-8'
)
left = sorted(set(re.findall(r'`(\[[A-Z ]+\])`', policy)))
print('Wrote server/worker.js.', f'Still to fill in: {", ".join(left)}' if left else '')
