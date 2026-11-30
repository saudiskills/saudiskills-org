#!/usr/bin/env python3
"""Build saudiskills.org/index.html from the portal build (portal/new.html).
Adds the Supabase bridge scripts and switches the default role to visitor."""
import sys, pathlib
src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '/home/claude/portal/new.html').read_text(encoding='utf-8')
out = pathlib.Path(__file__).resolve().parent.parent / 'index.html'
a = "const ROLE = { admin: true, uid: '', known: false };"
assert src.count(a) == 1, 'ROLE default not found'
src = src.replace(a, "const ROLE = { admin: false, uid: '', known: false };")
head_inj = ('<meta name="robots" content="index,follow">\n'
            '<script src="assets/js/supabase.js"></script>\n'
            '<script src="assets/js/config.js"></script>\n'
            '<script src="assets/js/sb-shim.js"></script>\n</head>')
assert src.count('</head>') >= 1
src = src.replace('</head>', head_inj, 1)
tail = '</body></html>'
assert src.rstrip().endswith(tail)
src = src.rstrip()[:-len(tail)] + '<script src="assets/js/sb-app.js"></script>\n' + tail + '\n'
out.write_text(src, encoding='utf-8')
print('built', out, len(src))
