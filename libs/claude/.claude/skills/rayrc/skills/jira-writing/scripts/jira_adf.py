#!/usr/bin/env python3
"""Write Jira Cloud descriptions and comments from Markdown, as ADF (REST API v3).

Why ADF and not wiki markup: Jira Cloud stores rich text as ADF. Wiki markup sent
to API v2 is converted, and the converter leaves *bold* and {{code}} as literal
text when they touch CJK characters or full-width punctuation (e.g. "（{{stg}} の").
Building ADF directly avoids that.

Markdown subset (one construct per line start):
  # .. ######        heading
  paragraph          consecutive lines are joined ("" between CJK, " " otherwise);
                     a line ending with two spaces or "\\" breaks the line
  **bold**  `code`  [text](url)  bare https://...   (code combines only with link)
  - item / * item / 1. item    lists, nested by indentation (2+ spaces)
  | a | b |  + |---|---|      table, first row = header; "\\|" for a literal pipe,
                               "<br>" for a line break inside a cell
  ```lang ... ```              code block
  > text                       quote
  > [!INFO] / [!NOTE] / [!WARNING] / [!SUCCESS] / [!ERROR]   panel (first line of a quote)
  ![alt](file.png)             image: an attachment of the issue with that file name,
  ![alt](file.png){width=70}   centered, 70 % of the text width unless {width=N} (1-100) or
  ![alt](file.png){layout=wide}  {layout=wide|full-width} is given
  ---                          horizontal rule
  \\* \\` \\[ \\|              escapes

Commands (credentials from ~/.netrc, machine <site>):
  md2adf FILE.md                         print ADF (images need --media name=uuid:WxH)
  get URL_OR_KEY [--out DIR]             save the issue JSON, print summary + description text
  attach URL_OR_KEY FILE...              upload attachments
  set-description URL_OR_KEY FILE.md [--backup-dir DIR] [--dry-run]
  comment URL_OR_KEY FILE.md [--dry-run]
  check URL_OR_KEY                       scan the stored description for leftover markup
URL_OR_KEY: https://<site>/browse/KEY-1, or KEY-1 with --site / $JIRA_SITE.
"""
import argparse, base64, json, netrc, os, re, struct, sys, time, urllib.error, urllib.parse, urllib.request, uuid

# ---------------------------------------------------------------- Markdown -> ADF

CJK = re.compile(r'[⺀-鿿　-〿＀-￯]')
INLINE = re.compile(
    r'(?P<esc>\\[\\`*\[\]|_])'
    r'|`(?P<code>[^`]+)`'
    r'|\[(?P<ltext>[^\]]+)\]\((?P<lurl>[^)\s]+)\)'
    r'|\*\*(?P<bold>.+?)\*\*'
    r'|(?P<url>https?://[^\s<>）)」』、。，]+)'
    r'|(?P<br><br\s*/?>)')
LEFTOVER = re.compile(r'\*\*|`|\]\(|\{\{|\}\}|^h[1-6]\. |\|\|')


def _text(t, marks):
    n = {'type': 'text', 'text': t}
    if marks:
        n['marks'] = [dict(m) for m in marks]
    return n


def inline(s, marks=()):
    out, pos = [], 0
    for m in INLINE.finditer(s):
        if m.start() > pos:
            out.append(_text(s[pos:m.start()], marks))
        # m.lastgroup is the last group that *closed* (e.g. 'lurl' for a link), so pick the branch explicitly
        g = next(k for k in ('esc', 'code', 'ltext', 'bold', 'url', 'br') if m.group(k) is not None)
        if g == 'esc':
            out.append(_text(m.group('esc')[1], marks))
        elif g == 'code':
            # code may combine only with link (ADF rule): drop strong/em
            keep = [x for x in marks if x['type'] == 'link']
            out.append(_text(m.group('code'), keep + [{'type': 'code'}]))
        elif g == 'ltext':
            out += inline(m.group('ltext'), list(marks) + [{'type': 'link', 'attrs': {'href': m.group('lurl')}}])
        elif g == 'bold':
            out += inline(m.group('bold'), list(marks) + [{'type': 'strong'}])
        elif g == 'url':
            u = m.group('url')
            out.append(_text(u, list(marks) + [{'type': 'link', 'attrs': {'href': u}}]))
        elif g == 'br':
            out.append({'type': 'hardBreak'})
        pos = m.end()
    if pos < len(s):
        out.append(_text(s[pos:], marks))
    merged = []
    for n in out:  # merge adjacent text nodes with identical marks
        if merged and n['type'] == 'text' and merged[-1]['type'] == 'text' and merged[-1].get('marks') == n.get('marks'):
            merged[-1]['text'] += n['text']
        else:
            merged.append(n)
    return [n for n in merged if n['type'] != 'text' or n['text']]


def para_from_lines(lines):
    content, buf = [], ''
    for i, raw in enumerate(lines):
        hard = raw.endswith('  ') or raw.endswith('\\')
        line = raw.rstrip('\\').strip()
        if buf and not buf.endswith('\n'):
            sep = '' if (CJK.match(buf[-1]) or CJK.match(line[:1] or 'a')) else ' '
            buf += sep
        buf += line
        if hard and i < len(lines) - 1:
            buf += '\n'
    parts = buf.split('\n')
    for i, p in enumerate(parts):
        content += inline(p)
        if i < len(parts) - 1:
            content.append({'type': 'hardBreak'})
    return {'type': 'paragraph', 'content': content}


RE_HEAD = re.compile(r'^(#{1,6})\s+(.*)$')
RE_LIST = re.compile(r'^(\s*)([-*]|\d+\.)\s+(.*)$')
RE_TSEP = re.compile(r'^\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\s*$')
RE_IMG = re.compile(r'^!\[([^\]]*)\]\(([^)]+)\)(?:\{([^}]*)\})?\s*$')
IMG_WIDTH_DEFAULT = 70  # an overview figure should dominate the view without filling every pixel
RE_PANEL = re.compile(r'^\[!(INFO|NOTE|WARNING|SUCCESS|ERROR)\]\s*(.*)$', re.I)


def split_cells(row):
    row = row.strip()
    if row.startswith('|'):
        row = row[1:]
    if row.endswith('|') and not row.endswith('\\|'):
        row = row[:-1]
    cells, cur, i = [], '', 0
    while i < len(row):
        if row[i] == '\\' and i + 1 < len(row) and row[i + 1] == '|':
            cur += '\\|'; i += 2; continue
        if row[i] == '|':
            cells.append(cur.strip()); cur = ''
        else:
            cur += row[i]
        i += 1
    cells.append(cur.strip())
    return cells


def table(rows):
    out = []
    for r, row in enumerate(rows):
        cells = []
        for c in split_cells(row):
            p = {'type': 'paragraph', 'content': inline(c)}
            cells.append({'type': 'tableHeader' if r == 0 else 'tableCell', 'attrs': {}, 'content': [p]})
        out.append({'type': 'tableRow', 'content': cells})
    return {'type': 'table', 'attrs': {'isNumberColumnEnabled': False, 'layout': 'default'}, 'content': out}


def parse_list(lines, i):
    """Parse a (possibly nested) list starting at lines[i]. Returns (node, next_i)."""
    m = RE_LIST.match(lines[i])
    base = len(m.group(1))
    ordered = m.group(2)[0].isdigit()
    node = {'type': 'orderedList' if ordered else 'bulletList', 'content': []}
    if ordered:
        node['attrs'] = {'order': int(m.group(2)[:-1])}
    while i < len(lines):
        m = RE_LIST.match(lines[i])
        if not m or len(m.group(1)) < base:
            break
        if len(m.group(1)) > base:  # deeper: child of the last item
            child, i = parse_list(lines, i)
            node['content'][-1]['content'].append(child)
            continue
        if m.group(2)[0].isdigit() != ordered:
            break
        text_lines = [m.group(3)]
        i += 1
        # continuation lines: indented deeper than the marker, not a list item, not blank
        while i < len(lines) and lines[i].strip() and not RE_LIST.match(lines[i]) and \
                len(lines[i]) - len(lines[i].lstrip()) > base:
            text_lines.append(lines[i]); i += 1
        node['content'].append({'type': 'listItem', 'content': [para_from_lines(text_lines)]})
    return node, i


def md2adf(md, media=None):
    media = media or {}
    lines = md.replace('\r\n', '\n').split('\n')
    return {'version': 1, 'type': 'doc', 'content': blocks(lines, media)}


def blocks(lines, media):
    out, i = [], 0
    while i < len(lines):
        line = lines[i]
        s = line.strip()
        if not s:
            i += 1; continue
        if s.startswith('```'):
            lang = s[3:].strip()
            j = i + 1
            while j < len(lines) and not lines[j].strip().startswith('```'):
                j += 1
            node = {'type': 'codeBlock', 'content': [{'type': 'text', 'text': '\n'.join(lines[i + 1:j])}]}
            if lang:
                node['attrs'] = {'language': lang}
            out.append(node); i = j + 1; continue
        m = RE_HEAD.match(s)
        if m:
            out.append({'type': 'heading', 'attrs': {'level': len(m.group(1))}, 'content': inline(m.group(2))})
            i += 1; continue
        if s == '---':
            out.append({'type': 'rule'}); i += 1; continue
        m = RE_IMG.match(s)
        if m:
            name = os.path.basename(m.group(2))
            if name not in media:
                raise SystemExit(f'image {name!r}: not attached to the issue (or no --media given)')
            mid, w, h = media[name]
            opts = dict(kv.split('=', 1) for kv in (m.group(3) or '').split() if '=' in kv)
            layout = opts.get('layout', 'center')
            ms_attrs = {'layout': layout}
            if layout not in ('wide', 'full-width'):  # width is ignored for wide / full-width
                ms_attrs.update(width=float(opts.get('width', IMG_WIDTH_DEFAULT)), widthType='percentage')
            out.append({'type': 'mediaSingle', 'attrs': ms_attrs,
                        'content': [{'type': 'media', 'attrs': {'type': 'file', 'id': mid, 'collection': '',
                                                                 'width': w, 'height': h, 'alt': m.group(1) or name}}]})
            i += 1; continue
        if s.startswith('|') and i + 1 < len(lines) and RE_TSEP.match(lines[i + 1].strip()):
            rows = [s]; j = i + 2
            while j < len(lines) and lines[j].strip().startswith('|'):
                rows.append(lines[j].strip()); j += 1
            out.append(table(rows)); i = j; continue
        if s.startswith('>'):
            q = []
            while i < len(lines) and lines[i].strip().startswith('>'):
                q.append(re.sub(r'^\s*>\s?', '', lines[i])); i += 1
            pm = RE_PANEL.match(q[0].strip())
            if pm:
                inner = ([pm.group(2)] if pm.group(2) else []) + q[1:]
                out.append({'type': 'panel', 'attrs': {'panelType': pm.group(1).lower()}, 'content': blocks(inner, media)})
            else:
                out.append({'type': 'blockquote', 'content': blocks(q, media)})
            continue
        if RE_LIST.match(line):
            node, i = parse_list(lines, i)
            out.append(node); continue
        p = []
        while i < len(lines) and lines[i].strip() and not (
                RE_HEAD.match(lines[i].strip()) or RE_LIST.match(lines[i]) or lines[i].strip().startswith(('```', '>', '|'))
                or RE_IMG.match(lines[i].strip()) or lines[i].strip() == '---'):
            p.append(lines[i]); i += 1
        out.append(para_from_lines(p))
    return out


def texts(node, path=''):
    """Yield (path, text) for every text node."""
    if isinstance(node, dict):
        if node.get('type') == 'text':
            yield path, node.get('text', ''), [m['type'] for m in node.get('marks', [])]
        for k, v in node.items():
            if k == 'content':
                for n, c in enumerate(v):
                    yield from texts(c, f"{path}/{node.get('type')}[{n}]")


def leftovers(adf):
    """Text that still looks like markup (a sign the conversion failed). Code and code blocks are skipped.
    Characters escaped on purpose (\\* \\`) are reported too; ignore those."""
    bad = []
    for p, t, marks in texts(adf):
        if 'code' in marks or 'codeBlock' in p:
            continue
        if LEFTOVER.search(t):
            bad.append((p, t))
    return bad


def shape(node):
    """Structure for comparison: types and texts, ignoring attrs Jira adds (localId etc.)."""
    if isinstance(node, dict):
        return (node.get('type'), node.get('text'), tuple(m['type'] for m in node.get('marks', [])),
                tuple(shape(c) for c in node.get('content', [])))
    return None

# ---------------------------------------------------------------- Jira REST


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


class Jira:
    def __init__(self, site):
        self.site = site
        auth = netrc.netrc().authenticators(site)
        if not auth:
            raise SystemExit(f'no ~/.netrc entry for machine {site}')
        self.auth = 'Basic ' + base64.b64encode(f'{auth[0]}:{auth[2]}'.encode()).decode()

    def req(self, method, path, body=None, headers=None, raw=False, follow=True):
        h = {'Authorization': self.auth, 'Accept': 'application/json'}
        h.update(headers or {})
        data = body
        if body is not None and not isinstance(body, (bytes, bytearray)):
            data = json.dumps(body, ensure_ascii=False).encode()
            h['Content-Type'] = 'application/json; charset=utf-8'
        r = urllib.request.Request(f'https://{self.site}{path}', data=data, method=method, headers=h)
        opener = urllib.request.build_opener() if follow else urllib.request.build_opener(NoRedirect)
        try:
            with opener.open(r) as resp:
                b = resp.read()
                return resp.status, (b if raw else (json.loads(b) if b else None)), resp.headers
        except urllib.error.HTTPError as e:
            b = e.read()
            if not follow and e.code in (301, 302, 303, 307):
                return e.code, b, e.headers
            raise SystemExit(f'{method} {path} -> HTTP {e.code}: {b[:500].decode(errors="replace")}')

    def issue(self, key, fields='summary,status,description,attachment'):
        return self.req('GET', f'/rest/api/3/issue/{key}?fields={fields}')[1]

    def media_map(self, key, local_paths=None):
        """file name -> (media uuid, width, height) for attachments of the issue.
        Width/height come from the local file when given (local_paths: name -> path), else from Jira."""
        local_paths = local_paths or {}
        out = {}
        for a in self.issue(key, 'attachment')['fields'].get('attachment') or []:
            code, _, hdr = self.req('GET', f"/rest/api/3/attachment/content/{a['id']}", follow=False)
            m = re.search(r'/file/([0-9a-f-]{36})/', hdr.get('Location', '') or '')
            if not m:
                continue
            lp = local_paths.get(a['filename'])
            w, h = image_size_bytes(open(lp, 'rb').read(65536)) if lp and os.path.exists(lp) else image_size_remote(self, a)
            out[a['filename']] = (m.group(1), w or 800, h or 600)
        return out


def image_size_bytes(b):
    if b[:8] == b'\x89PNG\r\n\x1a\n':
        return struct.unpack('>II', b[16:24])
    if b[:2] == b'\xff\xd8':  # JPEG: walk segments to SOFn
        i = 2
        while i < len(b) - 9:
            if b[i] != 0xFF:
                i += 1; continue
            marker, seglen = b[i + 1], struct.unpack('>H', b[i + 2:i + 4])[0]
            if marker in (0xC0, 0xC1, 0xC2):
                h, w = struct.unpack('>HH', b[i + 5:i + 9]); return w, h
            i += 2 + seglen
    return None, None


def image_size_remote(j, att):
    _, b, _ = j.req('GET', f"/rest/api/3/attachment/content/{att['id']}", raw=True, headers={'Range': 'bytes=0-65535'})
    w, h = image_size_bytes(b)
    return (w or 800), (h or 600)


def parse_target(t, site):
    m = re.match(r'https?://([^/]+)/browse/([A-Z][A-Z0-9_]+-\d+)', t)
    if m:
        return m.group(1), m.group(2)
    site = site or os.environ.get('JIRA_SITE')
    if not site:
        raise SystemExit('give a browse URL, or --site / $JIRA_SITE with a key')
    return site, t


def adf_plain(adf):
    return '\n'.join(t for _, t, _ in texts(adf))

# ---------------------------------------------------------------- commands


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--site')
    sub = ap.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('md2adf'); p.add_argument('file'); p.add_argument('--media', action='append', default=[])
    p = sub.add_parser('get'); p.add_argument('target'); p.add_argument('--out')
    p = sub.add_parser('attach'); p.add_argument('target'); p.add_argument('files', nargs='+')
    for name in ('set-description', 'comment'):
        p = sub.add_parser(name); p.add_argument('target'); p.add_argument('file')
        p.add_argument('--dry-run', action='store_true'); p.add_argument('--backup-dir', default='.')
    p = sub.add_parser('check'); p.add_argument('target')
    a = ap.parse_args()

    if a.cmd == 'md2adf':
        media = {}
        for spec in a.media:
            n, rest = spec.split('=', 1); mid, wh = rest.split(':'); w, h = wh.split('x')
            media[n] = (mid, int(w), int(h))
        adf = md2adf(open(a.file, encoding='utf-8').read(), media)
        print(json.dumps(adf, ensure_ascii=False, indent=1))
        for p_, t in leftovers(adf):
            print(f'WARN leftover markup at {p_}: {t[:80]!r}', file=sys.stderr)
        return

    site, key = parse_target(a.target, a.site)
    j = Jira(site)

    if a.cmd == 'get':
        d = j.issue(key, 'summary,status,issuetype,parent,description,attachment,comment')
        if a.out:
            fn = os.path.join(a.out, f"{time.strftime('%Y%m%d_%H%M%S')}_jira_{key}.json")
            json.dump(d, open(fn, 'w', encoding='utf-8'), ensure_ascii=False, indent=1); print('saved', fn)
        f = d['fields']
        print(key, '|', f['summary'], '|', f['status']['name'], '| parent', (f.get('parent') or {}).get('key'))
        print('attachments:', [x['filename'] for x in f.get('attachment') or []])
        print('comments:', (f.get('comment') or {}).get('total'))
        print('--- description (text only) ---'); print(adf_plain(f['description']) if f.get('description') else '(empty)')
        return

    if a.cmd == 'attach':
        for fn in a.files:
            bnd = uuid.uuid4().hex
            body = (f'--{bnd}\r\nContent-Disposition: form-data; name="file"; filename="{os.path.basename(fn)}"\r\n'
                    f'Content-Type: application/octet-stream\r\n\r\n').encode() + open(fn, 'rb').read() + f'\r\n--{bnd}--\r\n'.encode()
            _, res, _ = j.req('POST', f'/rest/api/3/issue/{key}/attachments', body,
                              {'X-Atlassian-Token': 'no-check', 'Content-Type': f'multipart/form-data; boundary={bnd}'})
            for x in res:
                print('attached', x['filename'], x['id'], x['size'])
        return

    if a.cmd == 'check':
        d = j.issue(key, 'description')['fields']['description']
        bad = leftovers(d) if d else []
        print('leftover markup:', bad if bad else 'none')
        sys.exit(1 if bad else 0)

    md = open(a.file, encoding='utf-8').read()
    imgs = {os.path.basename(p): os.path.join(os.path.dirname(os.path.abspath(a.file)), p)
            for p in re.findall(r'(?m)^\s*!\[[^\]]*\]\(([^)]+)\)(?:\{[^}]*\})?\s*$', md)}
    media = j.media_map(key, imgs) if imgs else {}
    adf = md2adf(md, media)
    bad = leftovers(adf)
    for p_, t in bad:
        print(f'WARN leftover markup at {p_}: {t[:80]!r}', file=sys.stderr)
    if a.dry_run:
        print(json.dumps(adf, ensure_ascii=False, indent=1)); return

    if a.cmd == 'set-description':
        cur = j.issue(key, 'description')
        fn = os.path.join(a.backup_dir, f"{time.strftime('%Y%m%d_%H%M%S')}_jira_{key}_description_before.json")
        json.dump(cur, open(fn, 'w', encoding='utf-8'), ensure_ascii=False, indent=1); print('backup', fn)
        code, _, _ = j.req('PUT', f'/rest/api/3/issue/{key}', {'fields': {'description': adf}})
        print('PUT description ->', code)
        stored = j.issue(key, 'description')['fields']['description']
    else:
        code, res, _ = j.req('POST', f'/rest/api/3/issue/{key}/comment', {'body': adf})
        print('POST comment ->', code, 'id', res.get('id'))
        stored = j.req('GET', f"/rest/api/3/issue/{key}/comment/{res['id']}")[1]['body']
    print('stored structure == sent:', shape(stored) == shape(adf))
    left = leftovers(stored)
    print('leftover markup in stored:', left if left else 'none')


if __name__ == '__main__':
    main()
