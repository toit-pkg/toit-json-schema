// Copyright (C) 2025 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *

import json-schema.regex_ as regex

main:
  r := regex.parse "a|b"
  expect (r.match "a")
  expect (r.match "b")
  expect-not (r.match "c")

  r = regex.parse "^a|b\$"
  expect (r.match "a")
  expect (r.match "b")
  expect-not (r.match "c")

  r = regex.parse "a*"
  expect (r.match "")
  expect (r.match "a")
  expect (r.match "aa")
  expect (r.match "b") // Regex is not anchored.

  r = regex.parse "^a*\$"
  expect (r.match "")
  expect (r.match "a")
  expect (r.match "aa")
  expect-not (r.match "b")

  r = regex.parse "a+"
  expect-not (r.match "")
  expect (r.match "a")
  expect (r.match "aa")
  expect-not (r.match "b")

  r = regex.parse "^a+\$"
  expect-not (r.match "")
  expect (r.match "a")
  expect (r.match "aa")
  expect-not (r.match "b")

  r = regex.parse "a?"
  expect (r.match "")
  expect (r.match "a")
  expect (r.match "aa") // Regex is not anchored.
  expect (r.match "b") // Regex is not anchored.

  r = regex.parse "^a?\$"
  expect (r.match "")
  expect (r.match "a")
  expect-not (r.match "aa")
  expect-not (r.match "b")

  r = regex.parse "a{2}"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")  // Regex is not anchored.

  r = regex.parse "^a{2}\$"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect-not (r.match "aaa")

  r = regex.parse "a{2,}"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")

  r = regex.parse "a{2,3}"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect (r.match "aaaa") // Regex is not anchored.

  r = regex.parse "^a{2,3}\$"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect-not (r.match "aaaa")

  r = regex.parse "a{2,3}?"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect (r.match "aaaa") // Regex is not anchored.

  r = regex.parse "^a{2,3}?\$"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect-not (r.match "aaaa")

  r = regex.parse "a{2,3}+"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect (r.match "aaaa")
  expect (r.match "aaaaa")

  r = regex.parse "^a{2,3}+\$"
  expect-not (r.match "")
  expect-not (r.match "a")
  expect (r.match "aa")
  expect (r.match "aaa")
  expect (r.match "aaaa")
  expect (r.match "aaaaa")

  r = regex.parse "(a|b)*"
  expect (r.match "")
  expect (r.match "a")
  expect (r.match "b")
  expect (r.match "ab")
  expect (r.match "ba")
  expect (r.match "abab")
  expect (r.match "c")  // Regex is not anchored.

  r = regex.parse "^(a|b)*\$"
  expect (r.match "")
  expect (r.match "a")
  expect (r.match "b")
  expect (r.match "ab")
  expect (r.match "ba")
  expect (r.match "abab")
  expect-not (r.match "c")

  r = regex.parse "^()*\$"
  expect (r.match "")
  expect-not (r.match "a")

  r = regex.parse "^()+\$"
  expect (r.match "")
  expect-not (r.match "a")

  r = regex.parse "^[0-9]*\$"
  expect (r.match "")
  expect (r.match "0")
  expect (r.match "12345")

  test-escapes
  test-char-classes
  test-groups
  test-non-ascii
  test-invalid
  test-unsupported
  test-long-strings

test pattern/string --matches/List=[] --fails/List=[]:
  r := regex.parse pattern
  matches.do: expect (r.match it) --message="'$pattern' should match '$it'"
  fails.do: expect-not (r.match it) --message="'$pattern' shouldn't match '$it'"

test-escapes:
  test "^\\d+\$" --matches=["0", "123"] --fails=["", "d", "12a", "߀"]
  test "^\\D\$" --matches=["d", "߀"] --fails=["1"]
  test "^\\w+\$" --matches=["aZ_9"] --fails=["", "a-b", "é"]
  test "^\\W\$" --matches=["-", "é"] --fails=["w"]
  test "^\\s\$" --matches=[" ", "\t", "\n", "\u{a0}", "\u{feff}"] --fails=["s", ""]
  test "^\\S\$" --matches=["s"] --fails=[" "]
  test "^\\d{4}-\\d{2}-\\d{2}\$" --matches=["2026-01-31"] --fails=["2026-1-31"]
  test "\\bfoo\\b" --matches=["foo", "a foo b", "éfoo"] --fails=["foobar", "a_foo"]
  test "\\Bfoo" --matches=["afoo"] --fails=["foo", " foo"]
  test "^\\x41\\u0042\\u{43}\\ud83d\\ude00\\cJ\$" --matches=["ABC😀\n"] --fails=["x41"]
  test "^\\.\\/\\\\\\-\$" --matches=["./\\-"] --fails=["a/\\-"]

test-char-classes:
  test "^[\\w.+-]+@[\\w-]+\\.[a-z]{2,}\$" --matches=["a.b+c-d@e-f.org"] --fails=["a b@c.org", "a@b.c"]
  test "^[\\d\\s]+\$" --matches=["1 2"] --fails=["d", "s"]
  test "^[^\\d]+\$" --matches=["abc"] --fails=["a1"]
  test "^[\\D]\$" --matches=["a"] --fails=["1"]
  test "^[\\w-.]\$" --matches=["-", ".", "a"] --fails=["+"]
  test "^[a\\-z]\$" --matches=["-", "a", "z"] --fails=["b"]
  test "^[\\b]\$" --matches=["\b"] --fails=["b"]
  test "^[^a-c]\$" --matches=["d", "^"] --fails=["a", "b", ""]

test-groups:
  test "^(?:ab)+\$" --matches=["ab", "abab"] --fails=["aba", "?:ab"]
  test "^(?<year>\\d+)\$" --matches=["2026"] --fails=["year"]
  test "^(?=.*\\d)(?=.*[a-z]).{4,}\$" --matches=["abc1"] --fails=["abcd", "1234", "a1"]
  test "^(?!foo)" --matches=["bar", ""] --fails=["foo", "foobar"]
  test "^(a|)\$" --matches=["a", ""] --fails=["b"]
  test "^a\$|" --matches=["a", "", "b"]

test-non-ascii:
  test "[a-z]" --matches=["éa"] --fails=["é", "😀"]
  test "[^a-z]" --matches=["é"] --fails=["a"]
  test "^.\$" --matches=["é", "😀"] --fails=["\n", "\u{2028}", "ab"]
  test "^[à-ü]{2}\$" --matches=["éè"] --fails=["é", "ee"]

test-invalid:
  ["(a", "[a", "a{", "a{1", "a{b}", "a{,2}", "\\", "\\u12", "\\xg0", "\\u{110000", "(?i", "\\p{L"].do:
    expect-throw-any: regex.parse it

test-unsupported:
  // It's not an error to have such a pattern in a schema.
  ["^\\p{Letter}+\$", "[\\p{L}]", "(?<=a)b", "(?<!a)b", "(a)\\1", "(?<x>a)\\k<x>",
      "(?i)ab", "(?i:ab)", "(?P<x>ab)", "(?>ab)", "\\pL"].do:
    r := regex.parse it
    expect-throw "Unsupported regular expression: $it": r.match "ab"

test-long-strings:
  long := "ab" * 5_000
  test "^[a-z]*\$" --matches=[long] --fails=["$(long)1"]
  test "^(a|b)*\$" --matches=[long] --fails=["$(long)1"]
  // Doesn't take exponential time.
  test "^(a+)+\$" --matches=["a" * 1000] --fails=["$("a" * 1000)b"]

expect-throw-any [block]:
  expect-not-null (catch block)
