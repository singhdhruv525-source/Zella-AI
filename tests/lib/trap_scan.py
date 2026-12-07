#!/usr/bin/env python3
"""Static scans of the test scripts' EXIT traps, for tests/lib/helpers_test.sh (#288).

Each trap is read as the shell reads it: each command is split into words as bash splits it, so a quoted body over several lines and
'"'"' joins are one argument, and a trap that names a function is checked in that function's body. Never line by line.
  trap_scan.py loud  <repo>   scripts whose cleanup trap can hide a failed cleanup or end with exit 0
  trap_scan.py leave <repo>   scripts with their own list (export ZELLA_OWN_DBS) whose EXIT trap never runs
                              zella_own_db_cleanup, so their databases stay behind
Prints the offending scripts' paths, space separated; nothing when every script passes.
"""
import os, re, sys

SKIP = {'helpers_test.sh', 'isolated_guard.sh', 'trap_scan_test.sh'}
CLEAN = 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"'


def words_from(text, i):
    """The shell words of the command starting at text[i], as bash splits them: single quotes (no escapes), double
    quotes (backslash escapes), a backslash outside quotes, '"'"' style joins into one word; the command ends at the
    first unquoted newline, ';', '&' or '|'."""
    words, cur, have, q, n = [], [], False, None, len(text)
    while i < n:
        c = text[i]
        if q == "'":
            if c == "'": q = None
            else: cur.append(c)
        elif q == '"':
            if c == '\\' and i + 1 < n and text[i + 1] in '"\\$`\n':
                cur.append(text[i + 1]); i += 1
            elif c == '"': q = None
            else: cur.append(c)
        elif c in "'\"":
            q = c; have = True
        elif c == '\\' and i + 1 < n:
            if text[i + 1] != '\n': cur.append(text[i + 1])
            i += 1; have = True
        elif c in ' \t':
            if have or cur: words.append(''.join(cur)); cur, have = [], False
        elif c in '\n;&|':
            break
        else:
            cur.append(c); have = True
        i += 1
    if q is not None:
        return None   # unterminated quote: not a command this scan can read
    if have or cur: words.append(''.join(cur))
    return words


def exit_traps(text):
    """The action of every `trap <action> ... EXIT` command in a script, read as the shell reads it."""
    out = []
    for m in re.finditer(r'(?m)(?:^|[;&|{(])[ \t]*trap[ \t]', text):
        w = words_from(text, m.end() - len('trap '))
        if w and len(w) >= 3 and w[0] == 'trap' and 'EXIT' in w[2:]:
            out.append(w[1])
    return out


def functions(text):
    """name -> body of each shell function written as name() { ... } (one line, or up to a closing brace line)."""
    f = {}
    for m in re.finditer(r'(?m)^\s*([A-Za-z_][A-Za-z_0-9]*)\(\)\s*\{', text):
        rest = text[m.end():]
        one = rest.split('\n', 1)[0]
        if one.rstrip().endswith('}'):
            f[m.group(1)] = one
        else:
            end = re.search(r'(?m)^\}', rest)
            f[m.group(1)] = rest[:end.start()] if end else rest
    return f


def resolved(action, funcs):
    """The trap's action, with a function it calls by name replaced by that function's body."""
    word = action.strip().split(None, 1)[0] if action.strip() else ''
    return funcs.get(word, '') + '\n' + action if word in funcs else action


def scripts(root):
    for d in ('tests', 'sql'):
        for dp, _, fs in os.walk(os.path.join(root, d)):
            for f in fs:
                if f.endswith('.sh') and f not in SKIP:
                    yield os.path.join(dp, f)


def uncommented(text):
    return '\n'.join(l for l in text.split('\n') if not l.lstrip().startswith('#'))


def loud(root):
    bad = []
    for p in scripts(root):
        t = uncommented(open(p, errors='replace').read()); funcs = functions(t)
        for a in exit_traps(t):
            body = resolved(a, funcs)
            if 'zella_own_db_cleanup' not in body:
                continue
            after = body[body.index('zella_own_db_cleanup'):]
            fails_loud = re.search(re.escape(CLEAN) + r'\s*\|\|\s*\{[^}]*\bexit\s+1\b', body) is not None
            if '/dev/null' in after.split('||', 1)[0] or not fails_loud:
                bad.append(os.path.relpath(p, root)); break
    return bad


def leave(root):
    bad = []
    for p in scripts(root):
        t = uncommented(open(p, errors='replace').read())
        if not re.search(r'export ZELLA_OWN_DBS', t):
            continue
        funcs = functions(t)
        if not any('zella_own_db_cleanup' in resolved(a, funcs) for a in exit_traps(t)):
            bad.append(os.path.relpath(p, root))
    return bad


if __name__ == '__main__':
    print(' '.join(sorted({'loud': loud, 'leave': leave}[sys.argv[1]](sys.argv[2]))))
