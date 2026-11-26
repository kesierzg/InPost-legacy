# Prints every key used with L(...) in the app sources, one per line, in the
# escaped form a .strings file expects (adjacent literals joined).
#   python3 -I tools/list_strings.py InPostLegacy
import re, sys, os
CALL = re.compile(r'\bL\(\s*((?:@?"(?:[^"\\\n]|\\.)*"\s*)+)\)')
PIECE = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
keys = []
root = sys.argv[1]
for name in sorted(os.listdir(root)):
    if not name.endswith(('.m', '.h')):
        continue
    src = open(os.path.join(root, name), encoding='utf-8').read()
    for m in CALL.finditer(src):
        key = ''.join(PIECE.findall(m.group(1)))
        if key not in keys:
            keys.append(key)
for k in keys:
    print(k)
