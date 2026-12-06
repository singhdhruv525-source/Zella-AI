"""Validate the outer transaction of a complete rollback, ignoring SQL literals.

validate.py <file>               a rollback (sql/rollback/run.sh): named *_rollback.sql, one outer BEGIN; ... COMMIT;
validate.py --migration <file>   a migration (the release rehearsal, CodeAnt on #284): the same single transaction,
                                 without the rollback's file name
validate.py --lock <file>        a migration or a rollback (the release rehearsal, CodeAnt on #288): right after its
                                 BEGIN (and only a SET or the read committed check before it), its first statement takes
                                 a shared schema lock: select pg_advisory_xact_lock(hashtextextended('<name>', 0)) (or a
                                 DO block whose first statement performs it), <name> one of LOCKS below. Nothing that
                                 reads or changes the schema may come first.
"""
import re
import sys
from pathlib import Path

# the shared schema locks a migration may take (one change at a time per chain): the general one, and the chains that
# document their own (the billing chain, legal holds, pricing versions)
LOCKS = ('zella_schema_change', 'zella_billing_chain', 'zella_legal_holds', 'zella_pricing_versions')
mode = sys.argv[1] if len(sys.argv) == 3 and sys.argv[1] in ('--migration', '--lock') else ''
migration = mode == '--migration'
path = Path(sys.argv[2] if mode else sys.argv[1])
sql = path.read_text()
# Tokenize quoted bodies before looking for transaction statements. Block comments may nest.
parts = []
origs = []   # the same tokens as written (quoted text and bodies kept, comments as a space), for --lock
i = 0
while i < len(sql):
    start, n_before = i, len(parts)
    if sql.startswith('--', i):
        end = sql.find('\n', i)
        i = len(sql) if end < 0 else end + 1
        parts.append(' ')
    elif sql.startswith('/*', i):
        depth = 1
        i += 2
        while depth and i < len(sql):
            if sql.startswith('/*', i): depth += 1; i += 2
            elif sql.startswith('*/', i): depth -= 1; i += 2
            else: i += 1
        if depth: sys.exit('refused: unterminated comment')
        parts.append(' ')
    elif sql[i] in "'\"":
        quote = sql[i]
        escaped = (quote == "'" and i > 0 and sql[i-1] in 'eE'
                   and (i < 2 or not (sql[i-2].isalnum() or sql[i-2] == '_')))
        i += 1
        while i < len(sql):
            if sql[i] == quote:
                i += 1
                if i < len(sql) and sql[i] == quote: i += 1; continue
                break
            if escaped and sql[i] == '\\': i += 1
            i += 1
        else: sys.exit('refused: unterminated quote')
        parts.append(' literal ')
    elif (m := re.match(r'[A-Za-z_\u0080-\U0010ffff][A-Za-z_0-9$\u0080-\U0010ffff]*', sql[i:])):
        # A whole identifier or keyword, as psql reads it: "a$b$" is one identifier, not the start of a dollar quote.
        parts.append(m.group()); i += len(m.group())
    elif (m := re.match(r'\$(?:[A-Za-z_][A-Za-z_0-9]*)?\$', sql[i:])):
        tag = m.group()
        end = sql.find(tag, i + len(tag))
        if end < 0: sys.exit('refused: unterminated dollar quote')
        i = end + len(tag)
        parts.append(' body ')
    else:
        parts.append(sql[i]); i += 1
    if len(parts) > n_before:
        origs.append(' ' if parts[-1] == ' ' else sql[start:i])
clean = ''.join(parts)
statements = [s.strip().lower() for s in clean.split(';') if s.strip()]
# psql reads inline COPY data as raw lines, not SQL, so this check can't see what follows it (#203).
if any(re.match(r'^copy\b.*\bfrom\s+stdin\b', s, re.DOTALL) for s in statements):
    sys.exit('refused: COPY FROM STDIN is not allowed in a ' + ('migration' if migration else 'rollback file'))
if migration and (len(statements) < 2 or statements[0] != 'begin' or statements[-1] != 'commit'
        or not clean.rstrip().endswith(';') or '\\' in clean
        or any(re.match(r'^(begin|start\s+transaction|commit|end|rollback|abort)\b', s) for s in statements[1:-1])):
    sys.exit('refused: expected one outer BEGIN; ... COMMIT; transaction (no psql commands, no other transaction statement)')
if mode == '' and (not path.name.endswith('_rollback.sql') or len(statements) < 2
        or statements[0] != 'begin' or statements[-1] != 'commit'
        or not clean.rstrip().endswith(';') or '\\' in clean
        or any(re.match(r'^(begin|start\s+transaction|commit|end|rollback|abort)\b', s)
               for s in statements[1:-1])):
    sys.exit('refused: expected a complete *_rollback.sql with one outer BEGIN; ... COMMIT; transaction')
if mode == '--lock':
    # the statements as written, split at the semicolons the tokenizer found outside quotes and bodies
    full, cur = [], []
    for p_, o_ in zip(parts, origs):
        if p_ == ';': full.append(''.join(cur).strip()); cur = []
        else: cur.append(o_)
    if ''.join(cur).strip(): full.append(''.join(cur).strip())
    full = [f for f in full if f]
    lock = r"select\s+(pg_catalog\.)?pg_advisory_xact_lock\(\s*(pg_catalog\.)?hashtextextended\(\s*'(" + '|'.join(LOCKS) + r")'\s*,\s*0\s*\)\s*\)"
    k = next((n for n, f in enumerate(full) if re.fullmatch(r'(?is)begin', f)), None)
    if k is None: sys.exit('refused: no BEGIN')
    for f in full[k + 1:]:
        low = f.lower()
        if re.match(r'(?is)set\s', f): continue
        # the read committed check (a DO block that only reads transaction_isolation and raises)
        if re.match(r'(?is)do\s', f) and 'transaction_isolation' in low and not re.search(r'\b(create|alter|drop|insert|update|delete|grant|revoke|truncate|comment|pg_get_|to_reg|perform|execute)\b', low):
            continue
        if re.fullmatch(r'(?is)' + lock, f): sys.exit(0)
        if re.match(r'(?is)do\s', f):
            body = re.search(r'(?s)\$[A-Za-z_0-9]*\$(.*)\$[A-Za-z_0-9]*\$', f)
            first = re.sub(r'(?is)^\s*(declare\b.*?\bbegin\b|begin\b)\s*', '', body.group(1)) if body else ''
            if re.match(r'(?is)perform\s+' + lock[len('select\\s+'):] + r'\s*;', first): sys.exit(0)
        sys.exit('refused: its first statement after BEGIN is not a shared schema lock (' + ', '.join(LOCKS) + '): ' + re.sub(r'\s+', ' ', f)[:80])
    sys.exit('refused: no statement after BEGIN')
