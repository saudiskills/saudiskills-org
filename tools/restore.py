#!/usr/bin/env python3
"""Restore tables from a backup.

Accepted inputs:
  - the weekly backup, decrypted and unpacked: the folder `out/` (one <table>.json per table), or any single <table>.json in it;
  - the daily snapshot (docs_snap.payload, e.g. saved from admin_snap_get): one JSON object {"docs": [...], "acad_kv": [...], ...};
  - an older docs.json (a plain array of documents).

Usage:
  SUPABASE_URL=... SUPABASE_SECRET_KEY=... python3 tools/restore.py <folder | file.json> [table ...]
  With no table names every table found in the backup is restored, except profiles and role_log (accounts are tied to
  the sign-in service: name them explicitly to restore them). Add --dry-run to only count the rows.

Rows are upserted on each table's primary key; nothing created after the backup is deleted."""
import json, os, sys, urllib.request, urllib.parse

# table -> primary key columns (on_conflict)
PK = {
    'docs': 'col,id', 'profiles': 'id', 'role_log': 'id',
    'acad_kv': 'skill,k', 'acad_struct': 'skill,code', 'acad_tests': 'skill,ph', 'acad_keys': 'skill,k', 'acad_files': 'skill,name',
    'acad_skill': 'skill', 'acad_ready': 'skill,cid', 'acad_log': 'id',
    'edit_requests': 'id', 'ws_checkins': 'key,cid', 'ws_invites': 'n,st,at', 'ws_codes': 'key',
    'exam_links': 'tok_hash', 'exam_sends': 'n,kind,at',
}
# restored first (documents before what refers to them)
ORDER = ['docs', 'acad_struct', 'acad_tests', 'acad_keys', 'acad_files', 'acad_skill', 'acad_kv', 'acad_ready', 'acad_log',
         'edit_requests', 'ws_codes', 'ws_invites', 'ws_checkins', 'exam_links', 'exam_sends', 'profiles', 'role_log']
OPT_IN = {'profiles', 'role_log'}


def load(src):
    """returns {table: [rows]}"""
    if os.path.isdir(src):
        out = {}
        for f in sorted(os.listdir(src)):
            if f.endswith('.json') and f[:-5] in PK:
                out[f[:-5]] = json.load(open(os.path.join(src, f), encoding='utf-8'))
        return out
    data = json.load(open(src, encoding='utf-8'))
    if isinstance(data, list):                      # docs.json or <table>.json of the weekly backup
        name = os.path.basename(src)[:-5] if src.endswith('.json') else 'docs'
        return {name if name in PK else 'docs': data}
    if isinstance(data, dict):                      # daily snapshot payload (possibly wrapped as {"payload": {...}})
        data = data.get('payload', data) if isinstance(data.get('payload'), dict) else data
        return {k: v for k, v in data.items() if k in PK and isinstance(v, list)}
    raise SystemExit('Unknown backup format')


def clean(table, r):
    if table == 'docs':                             # docs carry only col, id, data (skill, cid, updated_at are set by the database)
        return {'col': r['col'], 'id': r['id'], 'data': r['data']}
    return r


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    dry = '--dry-run' in sys.argv
    if not args:
        raise SystemExit(__doc__)
    tables = load(args[0])
    want = args[1:] or [t for t in tables if t not in OPT_IN]
    unknown = [t for t in want if t not in PK]
    if unknown:
        raise SystemExit('Unknown table(s): ' + ', '.join(unknown))
    if not dry:
        url, key = os.environ['SUPABASE_URL'].rstrip('/'), os.environ['SUPABASE_SECRET_KEY']
    for t in sorted(want, key=lambda x: ORDER.index(x) if x in ORDER else 99):
        rows = [clean(t, r) for r in tables.get(t, [])]
        if dry or not rows:
            print(t, len(rows), 'rows' + (' (dry run)' if dry else ''))
            continue
        for i in range(0, len(rows), 500):
            req = urllib.request.Request(f'{url}/rest/v1/{t}?on_conflict={urllib.parse.quote(PK[t])}', data=json.dumps(rows[i:i + 500]).encode(), method='POST',
                                         headers={'apikey': key, 'content-type': 'application/json',
                                                  'prefer': 'resolution=merge-duplicates,return=minimal'})
            urllib.request.urlopen(req).read()
            print(t, 'restored', min(i + 500, len(rows)), '/', len(rows))


if __name__ == '__main__':
    main()
