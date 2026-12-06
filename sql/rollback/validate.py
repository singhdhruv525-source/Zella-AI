"""Validate the outer transaction of a complete rollback, ignoring SQL literals.

validate.py <file>               a rollback (sql/rollback/run.sh): named *_rollback.sql, one outer BEGIN; ... COMMIT;
validate.py --migration <file>   a migration (the release rehearsal, CodeAnt on #284): the same single transaction,
                                 without the rollback's file name
"""
import re
import sys
from pathlib import Path

migration = len(sys.argv) == 3 and sys.argv[1] == '--migration'
path = Path(sys.argv[2] if migration else sys.argv[1])
sql = path.read_text()
# Tokenize quoted bodies before looking for transaction statements. Block comments may nest.
parts = []
i = 0
while i < len(sql):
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
clean = ''.join(parts)
statements = [s.strip().lower() for s in clean.split(';') if s.strip()]
# psql reads inline COPY data as raw lines, not SQL, so this check can't see what follows it (#203).
if any(re.match(r'^copy\b.*\bfrom\s+stdin\b', s, re.DOTALL) for s in statements):
    sys.exit('refused: COPY FROM STDIN is not allowed in a ' + ('migration' if migration else 'rollback file'))
if migration and (len(statements) < 2 or statements[0] != 'begin' or statements[-1] != 'commit'
        or not clean.rstrip().endswith(';') or '\\' in clean
        or any(re.match(r'^(begin|start\s+transaction|commit|end|rollback|abort)\b', s) for s in statements[1:-1])):
    sys.exit('refused: expected one outer BEGIN; ... COMMIT; transaction (no psql commands, no other transaction statement)')
if (not migration) and (not path.name.endswith('_rollback.sql') or len(statements) < 2
        or statements[0] != 'begin' or statements[-1] != 'commit'
        or not clean.rstrip().endswith(';') or '\\' in clean
        or any(re.match(r'^(begin|start\s+transaction|commit|end|rollback|abort)\b', s)
               for s in statements[1:-1])):
    sys.exit('refused: expected a complete *_rollback.sql with one outer BEGIN; ... COMMIT; transaction')
