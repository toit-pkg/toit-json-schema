// Copyright (C) 2025 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import json-schema
import json-schema.resource-loader show ResourceLoader
import json-schema.uri show *

main:
  test-merge
  test-resolve
  test-normalize
  test-relative-ids

test-merge:
  // Merge base URI without an authority.
  base := UriReference
      --scheme=null
      --authority=null
      --path="/foo/bar/bogus"
      --query=null
      --fragment=null
  relative-path := "relative"
  expected := "/foo/bar/relative"
  actual := UriReference.merge_ --base=base --relative-path=relative-path
  expect-equals expected actual

  // Merge base URI with an authority and path.
  base = UriReference
      --scheme=null
      --authority="authority"
      --path="/foo/bar/bogus"
      --query=null
      --fragment=null
  relative-path = "relative"
  expected = "/foo/bar/relative"
  actual = UriReference.merge_ --base=base --relative-path=relative-path
  expect-equals expected actual

test-resolve:
  // From https://datatracker.ietf.org/doc/html/rfc3986#section-5.4.
  base := "http://a/b/c/d;p?q"
  {
    "g:h": "g:h",
    "g": "http://a/b/c/g",
    "./g": "http://a/b/c/g",
    "g/": "http://a/b/c/g/",
    "/g": "http://a/g",
    "//g": "http://g",
    "?y": "http://a/b/c/d;p?y",
    "g?y": "http://a/b/c/g?y",
    "#s": "http://a/b/c/d;p?q#s",
    "g#s": "http://a/b/c/g#s",
    "g?y#s": "http://a/b/c/g?y#s",
    ";x": "http://a/b/c/;x",
    "g;x": "http://a/b/c/g;x",
    "g;x?y#s": "http://a/b/c/g;x?y#s",
    "": "http://a/b/c/d;p?q",
    ".": "http://a/b/c/",
    "./": "http://a/b/c/",
    "..": "http://a/b/",
    "../": "http://a/b/",
    "../g": "http://a/b/g",
    "../..": "http://a/",
    "../../": "http://a/",
    "../../g": "http://a/g",
    "../../../g": "http://a/g",
    "../../../../g": "http://a/g",
    "/./g": "http://a/g",
    "/../g": "http://a/g",
    "g.": "http://a/b/c/g.",
    ".g": "http://a/b/c/.g",
    "g..": "http://a/b/c/g..",
    "..g": "http://a/b/c/..g",
    "./../g": "http://a/b/g",
    "./g/.": "http://a/b/c/g/",
    "g/./h": "http://a/b/c/g/h",
    "g/../h": "http://a/b/c/h",
    "g;x=1/./y": "http://a/b/c/g;x=1/y",
    "g;x=1/../y": "http://a/b/c/y",
    "g?y/./x": "http://a/b/c/g?y/./x",
    "g?y/../x": "http://a/b/c/g?y/../x",
    "g#s/./x": "http://a/b/c/g#s/./x",
    "g#s/../x": "http://a/b/c/g#s/../x",
  }.do: | reference/string expected/string |
    resolve base reference expected

  resolve "http://example.com" "g" "http://example.com/g"
  resolve "http://example.com?q" "g" "http://example.com/g"
  resolve "http://example.com/a/b/c.json" "../d.json" "http://example.com/a/d.json"

resolve base/string reference/string expected/string:
  actual := (UriReference.parse reference).resolve --base=(UriReference.parse base)
  expect-equals expected actual.to-string

test-normalize:
  {
    "HTTP://Example.COM/%7euser/a%2fb/%c3%a9": "http://example.com/~user/a%2Fb/%C3%A9",
    "http://example.com/a:b,c/é f": "http://example.com/a:b,c/%C3%A9%20f",
    "http://example.com/s?name=a&v=1%262/?": "http://example.com/s?name=a&v=1%262/?",
    "http://user:pw@example.com:8080": "http://user:pw@example.com:8080",
    "http://[2001:DB8::1]/a": "http://[2001:db8::1]/a",
    "http://[::1]:8080/a": "http://[::1]:8080/a",
    "urn:uuid:7bbde8cb": "urn:uuid:7bbde8cb",
  }.do: | uri/string expected/string |
    normalized := (UriReference.parse uri).normalize
    expect-equals expected normalized.to-string
    expect-equals expected normalized.normalize.to-string

class TestLoader implements ResourceLoader:
  resources/Map

  constructor .resources:

  load url/string -> any:
    return resources[url]

test-relative-ids:
  schema := json-schema.build {
    "\$id": "person.json",
    "properties": { "age": { "\$ref": "#/\$defs/age" } },
    "\$defs": { "age": { "type": "integer" } },
  }
  expect (schema.validate { "age": 3 }).is-valid
  expect-not (schema.validate { "age": "3" }).is-valid

  // The ID of a loaded schema is relative to its URL.
  schema = json-schema.build --resource-loader=(TestLoader {
    "http://example.com/a/b.json?x=1&y=2": { "\$id": "../c.json", "\$ref": "d.json" },
    "http://example.com/d.json": { "type": "integer" },
  }) { "\$ref": "http://example.com/a/b.json?x=1&y=2" }
  expect (schema.validate 3).is-valid
  expect-not (schema.validate "3").is-valid
