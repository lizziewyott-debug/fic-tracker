# Removes the `const` that a moved word broke.
#
# Run after tool/extract_strings.py:
#
#     python3 tool/fix_consts.py
#
# It reads the compiler's list of errors, finds the `const` that made each one,
# and drops it. A `const` declaration becomes `final`, so the name keeps its
# value. It repeats until no const error is left.
import re
import subprocess
import sys

FLUTTER = '.tools/flutter/bin/dart'
DECL = re.compile(r'(?m)^(\s*)(?:static\s+)?const\s+')


def errors():
    out = subprocess.run(
        [FLUTTER, 'analyze', '--format', 'machine'],
        capture_output=True, text=True, check=False).stdout
    found = []
    for line in out.splitlines():
        parts = line.split('|')
        if len(parts) < 8 or parts[0] != 'ERROR':
            continue
        message = parts[7].lower()
        if 'constant' not in message:
            continue
        found.append((parts[3], int(parts[4]), int(parts[5]), parts[7]))
    return found


def fix(path, line, column):
    with open(path, encoding='utf-8') as handle:
        text = handle.read()
    lines = text.split('\n')
    offset = sum(len(part) + 1 for part in lines[:line - 1]) + column - 1
    at = text.rfind('const ', 0, offset + 1)
    if at < 0:
        return False
    before = text[max(0, at - 40):at]
    # A declaration keeps its name: `const x = ...` becomes `final x = ...`.
    tail = text[at + 6:at + 90]
    declaration = bool(re.match(r'[A-Za-z_<>, ?\[\]]*\b[A-Za-z_][A-Za-z0-9_]*\s*=', tail))
    if declaration and ('static ' in before or at == 0 or
                        text[at - 1] == '\n' or before.rstrip().endswith('{')):
        text = text[:at] + 'final ' + text[at + 6:]
    else:
        text = text[:at] + text[at + 6:]
    with open(path, 'w', encoding='utf-8') as handle:
        handle.write(text)
    return True


def main():
    for round_number in range(1, 41):
        found = errors()
        if not found:
            print('no const errors left after %d rounds' % (round_number - 1))
            return
        print('round %d: %d const errors' % (round_number, len(found)))
        seen = set()
        for path, line, column, message in found:
            key = (path, line)
            if key in seen:
                continue
            seen.add(key)
            fix(path, line, column)
    print('const errors still there; run again by hand')
    sys.exit(1)


if __name__ == '__main__':
    main()
