# Puts back a value that a second run of the tool wrapped in tr().
#
# A word such as `${error}` is a value inside a map, not a word a reader sees
# on its own. One run of the tool may wrap it in tr('screen....value1'). This
# reads the key's English (`{value1}`), sees that it is only a place, and puts
# the value back.
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UI = os.path.join(ROOT, 'lib', 'ui')
JSON_PATH = os.path.join(ROOT, 'assets', 'i18n', 'en.json')

CALL = re.compile(
    r"tr\(\s*'([^']+)'\s*,\s*<String, String>\{\s*"
    r"'value1':\s*'((?:[^'\\]|\\.)*)'\s*\}\s*\)", re.S)


def main():
    with open(JSON_PATH, encoding='utf-8') as handle:
        words = json.load(handle)
    places = {k for k, v in words.items() if re.fullmatch(r'(\{value\d+\})+', v)}
    files = []
    for folder, _, names in os.walk(UI):
        files += [os.path.join(folder, n) for n in names if n.endswith('.dart')]
    files.append(os.path.join(ROOT, 'lib', 'app.dart'))
    count = [0]
    for path in files:
        with open(path, encoding='utf-8') as handle:
            text = handle.read()
        original = text
        for _ in range(8):
            replaced = [0]

            def put_back(match):
                if match.group(1) not in places:
                    return match.group(0)
                replaced[0] += 1
                return "'%s'" % match.group(2)

            text = CALL.sub(put_back, text)
            count[0] += replaced[0]
            if replaced[0] == 0:
                break
        if text != original:
            with open(path, 'w', encoding='utf-8') as handle:
                handle.write(text)
    print('values put back: %d' % count[0])


if __name__ == '__main__':
    main()
