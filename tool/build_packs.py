#!/usr/bin/env python3
"""Builds the Format Packs (FORMATS_BLUEPRINT.md section 5.3).

    python3 tool/build_packs.py --out dist/packs --base-url https://github.com/OWNER/fyleon-packs/releases/download/packs-latest

For every packs/<id>/pack.json:
  * checks id / kind (D or W only, never native code) / allowed file types (same rules as the app),
  * makes a deterministic zip  <id>-<version>.zip  (sorted names, fixed dates: same input = same sha256),
  * writes packs_index.json (sizes, sha256, urls),
  * signs packs_index.json with Ed25519 -> packs_index.json.sig (base64), key from the env PACKS_SIGNING_KEY
    (base64 of the 32-byte private seed, a GitHub secret made by the "Packs key" workflow).
Without the key it stops (an unsigned list is refused by the app anyway).
"""
import argparse
import base64
import hashlib
import json
import os
import re
import sys
import zipfile

ID_RE = re.compile(r'^[a-z0-9][a-z0-9-]{1,40}$')
DATA_EXTS = {'json', 'txt', 'md', 'csv', 'tsv', 'xml', 'ttf', 'otf', 'png', 'webp', 'svg', 'bin', 'dat', 'sf2', 'icc', 'traineddata', 'license'}
FORBIDDEN = {'so', 'dex', 'jar', 'apk', 'aab', 'class', 'exe', 'dll', 'dylib', 'sh', 'bat', 'js', 'py', 'kt', 'dart', 'odex', 'oat', 'vdex'}
FIXED_DATE = (2020, 1, 1, 0, 0, 0)


def fail(msg):
    print(f'ERROR: {msg}', file=sys.stderr)
    sys.exit(1)


def check_files(kind, names):
    for n in names:
        base = n.split('/')[-1].lower()
        ext = base.rsplit('.', 1)[1] if '.' in base else ('license' if base == 'license' else '')
        if ext in FORBIDDEN:
            return f'code file not allowed: {n}'
        if ext == 'wasm':
            if kind != 'W':
                return f'data pack cannot contain a module: {n}'
            continue
        if ext not in DATA_EXTS:
            return f'file type not allowed: {n}'
    return None


def build_pack(src, out_dir, base_url):
    meta = json.load(open(os.path.join(src, 'pack.json'), encoding='utf-8'))
    pid = meta.get('id', '')
    kind = str(meta.get('kind', '')).upper()
    ver = meta.get('version')
    if not ID_RE.match(pid) or pid != os.path.basename(src):
        fail(f'{src}: id must match the folder name and be lower-case letters/digits/-')
    if kind not in ('D', 'W'):
        fail(f'{pid}: kind must be D or W (native packs are never downloadable)')
    if not isinstance(ver, int) or ver < 1:
        fail(f'{pid}: version must be a whole number >= 1')
    names = []
    for root, _, files in os.walk(src):
        for f in files:
            names.append(os.path.relpath(os.path.join(root, f), src).replace(os.sep, '/'))
    names.sort()
    bad = check_files(kind, names)
    if bad:
        fail(f'{pid}: {bad}')
    zip_name = f'{pid}-{ver}.zip'
    zip_path = os.path.join(out_dir, zip_name)
    with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
        for n in names:
            info = zipfile.ZipInfo(n, FIXED_DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            with open(os.path.join(src, n), 'rb') as fh:
                z.writestr(info, fh.read())
    data = open(zip_path, 'rb').read()
    entry = {
        'id': pid,
        'name': meta.get('name', pid),
        'category': meta.get('category', 'misc'),
        'kind': kind,
        'version': ver,
        'sizeBytes': len(data),
        'sha256': hashlib.sha256(data).hexdigest(),
        'url': f'{base_url.rstrip("/")}/{zip_name}',
        'formats': meta.get('formats', []),
        'tags': meta.get('tags', []),
        'description': meta.get('description', ''),
        'license': meta.get('license', ''),
    }
    if meta.get('disabled'):
        entry['disabled'] = True
    print(f'  {zip_name}: {len(data)} bytes, sha256 {entry["sha256"][:16]}...')
    return entry


def sign(data):
    key = os.environ.get('PACKS_SIGNING_KEY', '').strip()
    if not key:
        fail('PACKS_SIGNING_KEY is not set (run the "Packs key" workflow once).')
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    sk = Ed25519PrivateKey.from_private_bytes(base64.b64decode(key))
    return base64.b64encode(sk.sign(data)).decode()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--src', default='packs')
    ap.add_argument('--out', default='dist/packs')
    ap.add_argument('--base-url', required=True)
    ap.add_argument('--min-app-build', type=int, default=0)
    a = ap.parse_args()
    if not a.base_url.startswith('https://'):
        fail('--base-url must be https')
    os.makedirs(a.out, exist_ok=True)
    packs = []
    for d in sorted(os.listdir(a.src)):
        src = os.path.join(a.src, d)
        if os.path.isfile(os.path.join(src, 'pack.json')):
            packs.append(build_pack(src, a.out, a.base_url))
    if not packs:
        fail('no packs found')
    index = {'indexVersion': 1, 'minAppBuild': a.min_app_build, 'packs': packs}
    body = json.dumps(index, indent=1, ensure_ascii=False).encode('utf-8')
    open(os.path.join(a.out, 'packs_index.json'), 'wb').write(body)
    open(os.path.join(a.out, 'packs_index.json.sig'), 'w').write(sign(body))
    print(f'{len(packs)} pack(s) built and signed in {a.out}')


if __name__ == '__main__':
    main()
