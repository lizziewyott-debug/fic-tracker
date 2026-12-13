# Read a Dart single-quoted string, with $name and ${...} inside.
#
# The plain regular expression sees the quote of a value inside ${...} as the
# end of the word, which can break the file. This reader follows the braces and
# the inner strings, so it finds the true end.

def read_string(text, start):
    """The (body, end) of the string that starts at text[start] == "'"."""
    assert text[start] == "'"
    i = start + 1
    while i < len(text):
        ch = text[i]
        if ch == '\\':
            i += 2
            continue
        if ch == "'":
            return text[start + 1:i], i + 1
        if ch == '$' and i + 1 < len(text) and text[i + 1] == '{':
            i = _skip_block(text, i + 1)
            continue
        i += 1
    return None, None


def _skip_block(text, start):
    """The place after the } that closes the { at text[start]."""
    depth = 0
    i = start
    while i < len(text):
        ch = text[i]
        if ch == "'":
            _, end = read_string(text, i)
            if end is None:
                return len(text)
            i = end
            continue
        if ch == '"':
            # A double-quoted string inside the value.
            i += 1
            while i < len(text):
                if text[i] == '\\':
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch == '{':
            depth += 1
        elif ch == '}':
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return len(text)


def split_word(body):
    """(text with {n} places, [expressions], or None when it is not safe)."""
    parts = []
    args = []
    plain = []
    i = 0
    while i < len(body):
        ch = body[i]
        if ch == '\\':
            plain.append(body[i:i + 2])
            i += 2
            continue
        if ch == '$' and i + 1 < len(body):
            nxt = body[i + 1]
            if nxt == '{':
                end = _skip_block(body, i + 1)
                expr = body[i + 1:end][1:-1]
                if not expr.strip():
                    return None, None
                args.append(expr)
                plain.append('{value%d}' % len(args))
                i = end
                continue
            if nxt.isalpha() or nxt == '_':
                j = i + 1
                while j < len(body) and (body[j].isalnum() or body[j] == '_'):
                    j += 1
                args.append(body[i + 1:j])
                plain.append('{value%d}' % len(args))
                i = j
                continue
            return None, None
        plain.append(ch)
        i += 1
    parts.append(''.join(plain))
    return ''.join(parts), args


def merge(first, second):
    """Two beside-each-other bodies as one, with a safe join."""
    import re as _re
    tail = _re.search(r'\$([A-Za-z_][A-Za-z0-9_]*)$', first)
    if tail is None:
        return first + second
    if not second or not (second[0].isalnum() or second[0] == '_'):
        return first + second
    return first[:-len(tail.group(0))] + '${%s}' % tail.group(1) + second
