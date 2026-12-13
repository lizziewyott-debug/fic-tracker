# Moves the English words of the screens into assets/i18n/en.json.
#
# Run:  python3 tool/extract_strings.py            (change the files)
#       python3 tool/extract_strings.py --dry-run  (only count and show)
#
# The tool looks for string literals that read as prose: a space inside, or a
# capital letter at the start. It skips keys, ids, paths, SQL, patterns and
# other code words. Each new word gets a key from the file it is in, such as
# `screen.library.work_list.12`, so a key stays put when its English changes.
#
# A word with a value inside, such as "3 fics", keeps its shape with a
# placeholder: it is stored as "{n} fics", and the code calls
# tr('key', {'n': '3'}). Two text pieces beside each other join first, so one
# sentence stays one key.
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(ROOT, 'lib', 'ui')
JSON_PATH = os.path.join(ROOT, 'assets', 'i18n', 'en.json')
EXTRA_FILES = [os.path.join(ROOT, 'lib', 'app.dart')]

# Lines that hold code words, not words a reader sees.
SKIP_LINE = re.compile(
    r"import |ValueKey|Key\(|package:|assets/|http|Uri\.|RegExp|rawQuery|"
    r"execute\(|SELECT |INSERT |UPDATE |DELETE |CREATE |case |== |!= |"
    r"\.dart|\.png|\.json|\.md|\.txt|\.sqlite|\.ficsync|utf-8|"
    r"'''|@override|'\d|'#|'\*|'/'|'\.'|' '"
)

# A literal that is a key or an id, not prose.
CODE_WORD = re.compile(r'^[a-z0-9_.\-/:]+$')

# A word that only lives in a map key position (`'title':`).
MAP_KEY = re.compile(r"^'[a-z_]+':")

# Quotes at the start and end of the literal.
LITERAL = re.compile(r"'((?:[^'\\\n]|\\.)*)'")

# Two text pieces beside each other: one sentence, one key.
ADJACENT = re.compile(
    r"'((?:[^'\\\n]|\\.)*)'[ \t]*\n[ \t]*'((?:[^'\\\n]|\\.)*)'")


def joined(text, extra):
    """One piece of text with the pieces that follow it."""
    while True:
        out = text + extra
        return out


def is_prose(text):
    if not text or len(text) < 2:
        return False
    if not re.search(r'[A-Za-z]', text):
        return False
    if CODE_WORD.match(text) and ' ' not in text:
        return False
    if ':' in text and text.split(':')[0].isidentifier():
        return False
    if text.startswith('Icons.'):
        return False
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


def import_line(path, used):
    depth = os.path.relpath(os.path.join(ROOT, 'lib', 'core', 'i18n',
                                         'strings.dart'), os.path.dirname(path))
    return "import '%s';" % depth.replace(os.sep, '/')


def key_base(path):
    if path.startswith(UI):
        rel = os.path.relpath(path, UI)
    else:
        rel = os.path.basename(path)
    rel = rel[:-5] if rel.endswith('.dart') else rel
    rel = rel.replace(os.sep, '.').replace('/', '.')
    rel = re.sub(r'[^A-Za-z0-9.]+', '.', rel).strip('.').lower()
    return 'screen.' + rel


def placeholders(text):
    """The text with {name} in place of $name, and the names used."""
    args = []
    simple = True

    def whole(match):
        args.append(match.group(1))
        return '{%s}' % match.group(1)

    text = re.sub(r'\$\{([A-Za-z_][A-Za-z0-9_]*)\}', whole, text)
    text = re.sub(r'\$([A-Za-z_][A-Za-z0-9_]*)', whole, text)
    if '$' in text:
        simple = False
    return text, args, simple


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
    skipped_dynamic = [0]
    sample = []
    changed = {}
    for path in files:
        with open(path, encoding='utf-8') as handle:
            text = handle.read()
        text = ADJACENT.sub(lambda m: "'%s%s'" % (m.group(1), m.group(2)), text)
        lines = text.split('\n')
        out = []
        counter = [0]
        for line in lines:
            if SKIP_LINE.search(line) or MAP_KEY.search(line.strip()):
                out.append(line)
                continue

            def swap(match):
                raw = match.group(1)
                before = line[:match.start()]
                after = line[match.end():]
                if after.startswith(':'):
                    return match.group(0)
                if before.rstrip().endswith(('==', '!=', 'case ', '- ')):
                    return match.group(0)
                shown = unescape(raw)
                if not is_prose(shown):
                    return match.group(0)
                stored, args, simple = placeholders(shown)
                if not simple:
                    skipped_dynamic[0] += 1
                    return match.group(0)
                if stored in by_value:
                    key = by_value[stored]
                else:
                    key = '%s.%s' % (key_base(path), slug(stored))
                    counter[0] += 1
                    while key in words:
                        counter[0] += 1
                        key = '%s.%s_%d' % (
                            key_base(path), slug(stored), counter[0])
                    words[key] = stored
                    by_value[stored] = key
                if args:
                    pairs = ', '.join(
                        "'%s': '${%s}'" % (a, a) for a in args)
                    call = "tr('%s', <String, String>{%s})" % (key, pairs)
                else:
                    call = "tr('%s')" % key
                total[0] += 1
                if len(sample) < 40:
                    sample.append((os.path.relpath(path, ROOT), shown, key))
                return call

            out.append(LITERAL.sub(swap, line))
        text = '\n'.join(out)
        if 'tr(' in text and "i18n/strings.dart" not in text:
            wanted = import_line(path, None)
            lines = text.split('\n')
            spots = [i for i, line in enumerate(lines)
                     if line.startswith('import ')]
            if spots:
                at = spots[-1] + 1
            else:
                at = [i for i, line in enumerate(lines)
                      if line.startswith('library;')]
                at = at[0] + 2 if at else 0
            lines.insert(at, wanted)
            text = '\n'.join(lines)
        changed[path] = text

    print('words moved: %d' % total[0])
    print('left alone (code inside): %d' % skipped_dynamic[0])
    for path, shown, key in sample:
        print('  %-46s %-44s %s' % (path, shown[:44].replace('\n', ' '), key))
    if dry:
        return
    for path, text in changed.items():
        with open(path, 'w', encoding='utf-8') as handle:
            handle.write(text)
    with open(JSON_PATH, 'w', encoding='utf-8') as handle:
        json.dump(dict(sorted(words.items())), handle, indent=2, ensure_ascii=False)
        handle.write('\n')
    print('en.json now holds %d words' % len(words))


if __name__ == '__main__':
    main()
