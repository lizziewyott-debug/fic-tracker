# Moves the English words of the screens into assets/i18n/en.json.
#
# Run:  python3 tool/extract_strings.py            (change the files)
#       python3 tool/extract_strings.py --dry-run  (only count and show)
#
# The tool looks for string literals that read as prose: a space inside, or a
# capital letter at the start. It skips keys, ids, paths, SQL, patterns and
# other code words. Each new word gets a key from the file it is in, such as
# `screen.library.work_list.saved_for_later`, so a key stays put when its
# English changes.
#
# A word with a value inside, such as "3 fics", keeps its shape with a
# placeholder: it is stored as "{value1} fics", and the code calls
# tr('key', {'value1': '$n'}). A reader that follows ${...} finds the true end
# of the word (see tool/dart_strings.py), so a quote inside a value is safe.
import json
import os
import re
import sys

from dart_strings import merge, read_string, split_word

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(ROOT, 'lib', 'ui')
JSON_PATH = os.path.join(ROOT, 'assets', 'i18n', 'en.json')
EXTRA_FILES = [os.path.join(ROOT, 'lib', 'app.dart')]

# Lines that hold code words, not words a reader sees.
SKIP_LINE = re.compile(
    r"^\s*import |ValueKey|Key\(|package:|assets/|https?://|Uri\.|RegExp|"
    r"rawQuery|execute\(|^\s*SELECT |^\s*INSERT |^\s*UPDATE |^\s*DELETE |"
    r"^\s*CREATE |^\s*case |^\s*'''|"
    r"@override|'\d|'#|'\*|'/'|'\.'|' '"
)

# A literal that is a key or an id, not prose.
CODE_WORD = re.compile(r'^[a-z0-9_.\-/:]+$')

# A word that only lives in a map key position (`'title':`).
MAP_KEY = re.compile(r"^'[a-z_]+':")

# Two plain text pieces beside each other: one sentence, one key.
ADJACENT = re.compile(
    r"'((?:[^'\\\n]|\\.)*)'([ \t]*\n[ \t]*|[ \t]+)'((?:[^'\\\n]|\\.)*)'")

# A word that is code the app runs, not words a reader sees.
CODE_WORDS = re.compile(
    r'function\s*\(|document\.|querySelector|textContent|return |=>|'
    r'<html|<div|</|\{\}|://|@media|!important|window\.|localStorage|'
    r'addEventListener|\.then\(|JSON\.|\bSELECT\b|\bFROM\b|\bJOIN\b|'
    r'\bWHERE\b|COLLATE|\bORDER BY\b|\bCOUNT\(')


def is_prose(text):
    if not text or len(text) < 2:
        return False
    if not re.search(r'[A-Za-z]', text):
        return False
    if CODE_WORD.match(text) and ' ' not in text:
        return False
    if text.startswith('Icons.') or CODE_WORDS.search(text):
        return False
    if re.fullmatch(r'(\{value\d+\})+', text):
        # A word that is only a value, such as "${name}".
        return True
    return ' ' in text or text[0].isupper()


def unescape(text):
    return (text.replace("\\'", "'")
            .replace('\\n', '\n')
            .replace('\\t', '\t')
            .replace('\\\\', '\\'))


def slug(text):
    words = re.sub(r'[^A-Za-z0-9 ]+', ' ', text).split()
    words = [w.lower() for w in words if len(w) > 1][:6]
    return '_'.join(words) or 'text'


def import_line(path):
    depth = os.path.relpath(
        os.path.join(ROOT, 'lib', 'core', 'i18n', 'strings.dart'),
        os.path.dirname(path))
    return "import '%s';" % depth.replace(os.sep, '/')


def key_base(path):
    rel = os.path.relpath(path, UI) if path.startswith(UI) else os.path.basename(path)
    rel = rel[:-5] if rel.endswith('.dart') else rel
    rel = rel.replace(os.sep, '.').replace('/', '.')
    rel = re.sub(r'[^A-Za-z0-9.]+', '.', rel).strip('.').lower()
    return 'screen.' + rel


def move_line(line, path, words, by_value, counter, stats):
    out = []
    i = 0
    last_end = None
    while i < len(line):
        at = line.find("'", i)
        if at < 0:
            out.append(line[i:])
            break
        before = line[:at]
        if before.rstrip().endswith(
                ('==', '!=', 'case ', '- ', 'ValueKey', 'Key(', 'import ')):
            out.append(line[i:])
            break
        body, end = read_string(line, at)
        if body is None:
            out.append(line[i:])
            break
        after = line[end:]
        value_in_map = before.rstrip().endswith(':')
        shown, args = split_word(body)
        if (shown is None or value_in_map or after.startswith(':')
                or before.rstrip().endswith(('==', '!=', 'case ', '- '))):
            out.append(line[i:end])
            i = end
            continue
        shown = unescape(shown)
        beside = last_end is not None and line[last_end:at].strip() == ''
        if not is_prose(shown) and not beside:
            out.append(line[i:end])
            i = end
            continue
        if shown in by_value:
            key = by_value[shown]
        else:
            key = '%s.%s' % (key_base(path), slug(shown))
            counter[0] += 1
            while key in words:
                counter[0] += 1
                key = '%s.%s_%d' % (key_base(path), slug(shown), counter[0])
            words[key] = shown
            by_value[shown] = key
        if args:
            pairs = []
            for number, expr in enumerate(args, start=1):
                pairs.append("'value%d': '${%s}'" % (number, expr))
            call = "tr('%s', <String, String>{%s})" % (key, ', '.join(pairs))
        else:
            call = "tr('%s')" % key
        stats[0] += 1
        out.append(line[i:at])
        out.append(call)
        i = end
        last_end = end
    return ''.join(out)


def main():
    dry = '--dry-run' in sys.argv
    with open(JSON_PATH, encoding='utf-8') as handle:
        words = json.load(handle)
    by_value = {v: k for k, v in words.items()}
    files = EXTRA_FILES[:]
    for folder, _, names in os.walk(UI):
        for name in sorted(names):
            if name.endswith('.dart'):
                files.append(os.path.join(folder, name))

    total = [0]
    sample = []
    changed = {}
    for path in files:
        with open(path, encoding='utf-8') as handle:
            text = handle.read()
        while ADJACENT.search(text):
            text = ADJACENT.sub(
                lambda m: "'%s'" % merge(m.group(1), m.group(3)), text)
        counter = [0]
        out = []
        for line in text.split('\n'):
            if SKIP_LINE.search(line) or MAP_KEY.search(line.strip()):
                out.append(line)
                continue
            out.append(move_line(line, path, words, by_value, counter, total))
        text = '\n'.join(out)
        # Two calls beside each other keep the same words, joined.
        text = join_calls(text)
        if 'tr(' in text and 'i18n/strings.dart' not in text:
            wanted = import_line(path)
            lines = text.split('\n')
            spots = [n for n, line in enumerate(lines) if line.startswith('import ')]
            if spots:
                at = spots[-1] + 1
            else:
                at = [n for n, line in enumerate(lines) if line.startswith('library;')]
                at = at[0] + 2 if at else 0
            lines.insert(at, wanted)
            text = '\n'.join(lines)
        changed[path] = text
        if total[0] and len(sample) < 12:
            sample.append(os.path.relpath(path, ROOT))

    print('words moved: %d' % total[0])
    print('files touched: %d' % len([p for p in changed if changed[p] != open(p).read()]))
    print('sample: %s' % ', '.join(sample))
    if dry:
        return
    for path, text in changed.items():
        with open(path, 'w', encoding='utf-8') as handle:
            handle.write(text)
    with open(JSON_PATH, 'w', encoding='utf-8') as handle:
        json.dump(dict(sorted(words.items())), handle, indent=2, ensure_ascii=False)
        handle.write('\n')
    print('en.json now holds %d words' % len(words))



def join_calls(text):
    """Put a + between two tr calls that sit beside each other."""
    out = []
    i = 0
    while True:
        at = text.find('tr(', i)
        if at < 0:
            out.append(text[i:])
            break
        out.append(text[i:at])
        # Walk to the matching close bracket.
        depth = 0
        j = at + 2
        while j < len(text):
            ch = text[j]
            if ch == "'":
                _, end = read_string(text, j)
                if end is None:
                    break
                j = end
                continue
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
                if depth == 0:
                    j += 1
                    break
            j += 1
        out.append(text[at:j])
        i = j
        # A second call right after this one joins with +.
        while i < len(text) and text[i] in ' \t\n':
            i += 1
        if text.startswith('tr(', i) and out:
            out.append(' + ')
    return ''.join(out)

if __name__ == '__main__':
    main()
