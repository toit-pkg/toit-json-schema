// Copyright (C) 2025 Toit contributors.
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file.

/**
A simple regular expression engine.

Supports the regular expressions of ECMA-262 (in unicode mode), with the
  exception of back references, look-behinds and unicode properties
  (`\p{...}`). Matching a pattern with one of these constructs throws.

There are no captures, so it is enough to know at which positions a token can
  end. Instead of backtracking, every token maps the set of all possible start
  positions to the set of all possible end positions. This way, the time doesn't
  grow exponentially, and the depth of the stack doesn't depend on the length of
  the string.
*/

class Regex:
  token/Token

  constructor .token:

  match str/string -> bool:
    // The expression isn't anchored.
    starts := {}
    (str.size + 1).repeat:
      // Skip the positions inside of multi-byte characters.
      if it == str.size or str[it]: starts.add it
    return not (token.advance str starts).is-empty

abstract class Token:
  /**
  Returns the positions where this token can end, if it starts at any of
    the given $positions.

  Must not modify the given $positions, but may return them.
  */
  abstract advance str/string positions/Set -> Set

/** A token that consumes exactly one character. */
abstract class CharToken extends Token:
  abstract matches c/int -> bool

  advance str/string positions/Set -> Set:
    result := {}
    positions.do: | pos/int |
      if pos < str.size and matches str[pos]:
        pos++
        while pos < str.size and str[pos] == null: pos++
        result.add pos
    return result

class Individual extends CharToken:
  c/int

  constructor .c:

  matches c/int -> bool:
    return this.c == c

class CharAny extends CharToken:
  matches c/int -> bool:
    return not is-line-terminator_ c

class CharClass extends CharToken:
  is-negated/bool
  individuals/List
  ranges/List
  classes/List  // Of CharToken, for escapes like `\d` inside of the class.

  constructor --.is-negated --.individuals=[] --.ranges=[] --.classes=[]:

  constructor.digit --.is-negated:
    individuals = []
    ranges = ['0', '9']
    classes = []

  constructor.word --.is-negated:
    individuals = ['_']
    ranges = ['a', 'z', 'A', 'Z', '0', '9']
    classes = []

  constructor.space --.is-negated:
    individuals = [' ', 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff]
    ranges = ['\t', '\r', 0x2000, 0x200a]
    classes = []

  matches c/int -> bool:
    return is-negated != (contains_ c)

  contains_ c/int -> bool:
    if individuals.contains c: return true
    for i := 0; i < ranges.size; i += 2:
      if ranges[i] <= c <= ranges[i + 1]: return true
    return classes.any: | token/CharToken | token.matches c

/**
A construct that isn't supported.

It is only an error to use it, so that schemas with such a pattern can still be
  read, for example to generate code for them.
*/
class Unsupported extends CharToken:
  pattern/string

  constructor .pattern:

  matches c/int -> bool:
    throw "Unsupported regular expression: $pattern"

  advance str/string positions/Set -> Set:
    throw "Unsupported regular expression: $pattern"

class Multi extends Token:
  token/Token
  min/int
  max/int?

  constructor .token --.min --.max:

  advance str/string positions/Set -> Set:
    min.repeat:
      if positions.is-empty: return positions
      positions = token.advance str positions

    // A position that was already reached with fewer repetitions doesn't lead
    // to anything new.
    result := {}
    result.add-all positions
    count := min
    while not positions.is-empty and (not max or count < max):
      positions = (token.advance str positions).filter: not result.contains it
      result.add-all positions
      count++
    return result

/** A token that doesn't consume anything, but restricts the positions. */
abstract class Assertion extends Token:
  abstract holds str/string pos/int -> bool

  advance str/string positions/Set -> Set:
    return positions.filter: holds str it

class BeginningEnd extends Assertion:
  is-beginning/bool

  constructor --.is-beginning:

  holds str/string pos/int -> bool:
    return pos == (is-beginning ? 0 : str.size)

class WordBoundary extends Assertion:
  static WORD_ ::= CharClass.word --is-negated=false
  is-negated/bool

  constructor --.is-negated:

  holds str/string pos/int -> bool:
    // The bytes of multi-byte characters are null or not part of a word.
    before := pos > 0 ? str[pos - 1] : null
    after := pos < str.size ? str[pos] : null
    is-boundary := (is-word_ before) != (is-word_ after)
    return is-negated != is-boundary

  static is-word_ c/int? -> bool:
    return c != null and WORD_.matches c

class LookAhead extends Assertion:
  token/Token
  is-negated/bool

  constructor .token --.is-negated:

  holds str/string pos/int -> bool:
    return is-negated == (token.advance str {pos}).is-empty

class Alternatives extends Token:
  tokens/List

  constructor .tokens:

  advance str/string positions/Set -> Set:
    result := {}
    tokens.do: | token/Token |
      result.add-all (token.advance str positions)
    return result

class Sequence extends Token:
  tokens/List

  constructor .tokens:

  advance str/string positions/Set -> Set:
    tokens.do: | token/Token |
      if positions.is-empty: return positions
      positions = token.advance str positions
    return positions

class Empty extends Token:
  advance str/string positions/Set -> Set:
    return positions

is-line-terminator_ c/int -> bool:
  return c == '\n' or c == '\r' or c == 0x2028 or c == 0x2029

parse str/string -> Regex:
  parser := Parser_ str
  token := parser.parse-alternative --delimiter=null
  return Regex token

class Parser_:
  pos := 0
  str/string

  constructor .str:

  map-escaped-char_ c/int -> int:
    if c == 'n': return '\n'
    if c == 'r': return '\r'
    if c == 't': return '\t'
    if c == '0': return '\0'
    if c == 'f': return '\f'
    if c == 'v': return '\v'
    if c == 'b': return '\b'
    if c == 'a': return '\a'
    return c

  peek-char_ -> int?:
    if pos >= str.size:
      return null
    return str[pos]

  consume-char_ -> int?:
    if pos >= str.size:
      return null
    result := peek-char_
    pos++
    // Skip surrogate pairs.
    while pos < str.size and str[pos] == null: pos++
    return result

  parse-atom -> Token:
    c := consume-char_
    if c == '.':
      return CharAny
    if c == '\\':
      if peek-char_ == 'b' or peek-char_ == 'B':
        return WordBoundary --is-negated=(consume-char_ == 'B')
      escaped := parse-escape_
      if escaped is int: return Individual escaped
      return escaped
    if c == '^':
      return BeginningEnd --is-beginning
    if c == '$':
      return BeginningEnd --is-beginning=false
    if c == '[':
      result := parse-char-class
      if consume-char_ != ']':
        throw "Expected ']'"
      return result
    if c == '(':
      return parse-group_
    return Individual c

  /** Parses a group. The opening parenthesis has already been consumed. */
  parse-group_ -> Token:
    is-look-ahead := false
    is-negated := false
    is-supported := true
    if peek-char_ == '?':
      consume-char_
      kind := consume-char_
      if kind == '=' or kind == '!':
        is-look-ahead = true
        is-negated = kind == '!'
      else if kind == '<' and (peek-char_ == '=' or peek-char_ == '!'):
        consume-char_
        is-supported = false
      else if kind == '<':
        // A named group. There are no captures, so the name isn't needed.
        while consume-char_ != '>':
          if pos >= str.size: throw "Expected '>'"
      else if kind != ':':
        // An extension of another language, like the flags in `(?i)`.
        is-supported = false
    result := parse-alternative --delimiter=')'
    if consume-char_ != ')':
      throw "Expected ')'"
    if not is-supported: return Unsupported str
    return is-look-ahead ? LookAhead result --is-negated=is-negated : result

  /**
  Parses an escape sequence. The backslash has already been consumed.

  Returns a character (as an integer) or a $CharToken.
  */
  parse-escape_ -> any:
    c := consume-char_
    if not c: throw "Expected escaped character"
    if c == 'd' or c == 'D': return CharClass.digit --is-negated=(c == 'D')
    if c == 'w' or c == 'W': return CharClass.word --is-negated=(c == 'W')
    if c == 's' or c == 'S': return CharClass.space --is-negated=(c == 'S')
    if c == 'x': return parse-hex_ 2
    if c == 'u':
      if peek-char_ == '{':
        end := str.index-of "}" pos
        if end == -1: throw "Expected '}': $str"
        consume-char_
        result := parse-hex_ (end - pos)
        consume-char_
        return result
      result := parse-hex_ 4
      if 0xd800 <= result <= 0xdbff and str[pos..].starts-with "\\u":
        // The first half of a surrogate pair.
        start := pos
        pos += 2
        if peek-char_ != '{':
          low := parse-hex_ 4
          if 0xdc00 <= low <= 0xdfff:
            return 0x10000 + ((result - 0xd800) << 10) + (low - 0xdc00)
        pos = start
      return result
    if c == 'c':
      letter := consume-char_
      if not letter or not ('a' <= letter <= 'z' or 'A' <= letter <= 'Z'):
        throw "Expected letter after '\\c': $str"
      return letter & 0x1f
    if '1' <= c <= '9': return Unsupported str
    if c == 'k' or c == 'p' or c == 'P':
      // Skip the name of the group or property. Some languages also allow a
      // property without braces: `\pL`.
      if peek-char_ == (c == 'k' ? '<' : '{'):
        end := str.index-of (c == 'k' ? ">" : "}") pos
        if end == -1: throw "Expected name: $str"
        pos = end + 1
      else:
        consume-char_
      return Unsupported str
    return map-escaped-char_ c

  parse-hex_ digits/int -> int:
    if digits < 1 or pos + digits > str.size:
      throw "Expected hexadecimal number: $str"
    result := int.parse str[pos..pos + digits] --radix=16 --if-error=:
      throw "Expected hexadecimal number: $str"
    pos += digits
    return result

  parse-number_ -> int:
    start := pos
    result := 0
    while true:
      c := peek-char_
      if not c or not '0' <= c <= '9':
        break
      consume-char_
      result = result * 10 + (c - '0')
    if pos == start: throw "Expected number: $str"
    return result

  parse-char-class -> Token:
    is-negated := false
    individuals := []
    ranges := []
    classes := []
    if peek-char_ == '^':
      consume-char_
      is-negated = true
    while pos < str.size:
      if peek-char_ == ']':
        return CharClass
            --is-negated=is-negated
            --individuals=individuals
            --ranges=ranges
            --classes=classes
      from := parse-class-char_
      if from is CharToken:
        classes.add from
        continue
      // A '-' is only a range if there is a character on both sides.
      if peek-char_ == '-' and pos + 1 < str.size and str[pos + 1] != ']':
        start := pos
        consume-char_
        to := parse-class-char_
        if to is int:
          ranges.add from
          ranges.add to
          continue
        pos = start
      individuals.add from
    throw "Expected ']'"

  parse-class-char_ -> any:
    c := consume-char_
    if c == '\\': return parse-escape_
    return c

  parse-multi -> Token:
    token := parse-atom
    while pos < str.size:
      c := peek-char_
      min/int := 0
      max/int? := null
      // Handle the modifiers (`+`, `?`, ...)
      if c == '?':
        consume-char_
        max = 1
      else if c == '*':
        consume-char_
      else if c == '+':
        consume-char_
        min = 1
      else if c == '{':
        consume-char_
        min = parse-number_
        if peek-char_ == ',':
          consume-char_
          if peek-char_ != '}':
            max = parse-number_
        else:
          max = min
        if not consume-char_ == '}':
          throw "Expected '}': $str"
      else:
        break
      // Lazy modifiers only matter for captures, which we don't have.
      if peek-char_ == '?': consume-char_
      token = Multi token --min=min --max=max
    return token

  parse-sequence --delimiter/int? -> Token?:
    tokens := List
    while pos < str.size:
      c := peek-char_
      if c == delimiter:
        break
      // Not super clean, but 'parse-sequence' is always called from 'parse-alternative'.
      if c == '|':
        break
      tokens.add parse-multi

    if tokens.size == 0:
      return Empty
    if tokens.size == 1:
      return tokens[0]
    return Sequence tokens

  parse-alternative --delimiter/int? -> Token:
    tokens := []
    while true:
      tokens.add (parse-sequence --delimiter=delimiter)
      if peek-char_ != '|': break
      consume-char_

    if tokens.size == 1:
      return tokens[0]
    return Alternatives tokens
