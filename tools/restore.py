#!/usr/bin/env python3
"""Restore the 'docs' table from a backup artifact (docs.json).
Usage: SUPABASE_URL=... SUPABASE_SECRET_KEY=... python3 tools/restore.py path/to/docs.json
Upserts every document (col,id). Does not delete documents created after the backup."""
import json, os, sys, urllib.request
url, key = os.environ['SUPABASE_URL'], os.environ['SUPABASE_SECRET_KEY']
rows = [{'col': r['col'], 'id': r['id'], 'data': r['data']} for r in json.load(open(sys.argv[1], encoding='utf-8'))]
for i in range(0, len(rows), 500):
    req = urllib.request.Request(url + '/rest/v1/docs?on_conflict=col,id', data=json.dumps(rows[i:i+500]).encode(), method='POST',
        headers={'apikey': key, 'content-type': 'application/json', 'prefer': 'resolution=merge-duplicates'})
    urllib.request.urlopen(req).read()
    print('restored', min(i + 500, len(rows)), '/', len(rows))
