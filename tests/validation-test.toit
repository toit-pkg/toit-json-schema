// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import json-schema
import json-schema.resource-loader show ResourceLoader

OPENAPI-DIALECT ::= "https://spec.openapis.org/oas/3.1/dialect/base"

main:
  test-multiple-of
  test-null-property
  test-overlapping-prefix-items
  test-annotations-for
  test-dialects
  test-discriminator-mapping
  test-discriminator-diamond

expect-valid schema/any value/any --valid/bool=true:
  result := (json-schema.build schema).validate value
  expect (valid == result.is-valid) --message="$schema with $value"

test-multiple-of:
  [[19.99, 0.01], [0.3, 0.1], [1.1, 0.1], [0.0075, 0.0001], [3, 0.5], [-4.35, 0.01],
      [0.0, 0.1], [0, 0.1], [12391239123, 1e-8], [1e300, 1e-300], [1e21, 8],
      [7.0, 7], [9e18, 9_000_000_000_000_000_000]].do:
    expect-valid {"multipleOf": it[1]} it[0]
  [[19.995, 0.01], [0.35, 0.1], [3.5, 2], [1, 0.3], [1e-9, 1e-8], [1e300, 7], [1e21, 7], [10, 4e1],
      [float.INFINITY, 0.1], [float.INFINITY, 7], [-float.INFINITY, 2], [1, float.INFINITY], [1, 0], [1.5, 0.0]].do:
    expect-valid {"multipleOf": it[1]} it[0] --valid=false

test-null-property:
  expect-valid {"const": {"a": null}} {"a": null}
  expect-valid {"const": {"a": null}} {"b": null} --valid=false
  expect-valid {"enum": [{"a": null}]} {"b": null} --valid=false
  expect-valid {"uniqueItems": true} [{"a": null}, {"b": null}]

test-overlapping-prefix-items:
  schema := {
    "allOf": [{"prefixItems": [true, true]}, {"prefixItems": [true]}],
    "unevaluatedItems": {"type": "string"},
  }
  expect-valid schema [1, 2, "a"]
  expect-valid schema [1, 2, 3] --valid=false

test-annotations-for:
  schema := json-schema.build {
    "title": "outer",
    "properties": {"a": {"title": "inner"}},
  }
  result := schema.validate {"a": 1}
  root := result.details.first.instance-pointer
  annotations := result.annotations-for root
  expect (annotations.any: it.keyword == "title" and it.value == "outer")
  annotations = result.annotations-for root["a"]
  expect-equals ["inner"] (annotations.map: it.value)
  expect-equals [] (result.annotations-for root["b"])
  expect-equals [] ((schema.validate {"a": 1} --no-collect-annotations).annotations-for root)

class TestLoader implements ResourceLoader:
  load url/string -> any:
    // Like the meta-schema of draft-07.
    return {"\$id": url, "type": ["object", "boolean"]}

test-dialects:
  // An empty fragment doesn't change the URI.
  expect-valid {"\$schema": "https://json-schema.org/draft/2020-12/schema#", "type": "integer"} 1
  expect-throw "Unsupported dialect: http://json-schema.org/draft-07/schema":
    json-schema.build --resource-loader=TestLoader {
      "\$schema": "http://json-schema.org/draft-07/schema#",
    }

test-discriminator-mapping:
  schema := {
    "\$schema": OPENAPI-DIALECT,
    "\$defs": {
      "Cat": {"required": ["purr"]},
      "Dog": {"required": ["bark"]},
    },
    "discriminator": {
      "propertyName": "kind",
      "mapping": {
        "cat": "#/\$defs/Cat",
        "kitten": "#/\$defs/Cat",
        "dog": "#/\$defs/Dog",
      },
    },
    "oneOf": [{"\$ref": "#/\$defs/Cat"}, {"\$ref": "#/\$defs/Dog"}, {"type": "null"}],
  }
  ["cat", "kitten"].do:
    expect-valid schema {"kind": it, "purr": 1}
    expect-valid schema {"kind": it, "bark": 1} --valid=false
  expect-valid schema {"kind": "dog", "bark": 1}
  expect-valid schema {"kind": "bird"} --valid=false

test-discriminator-diamond:
  schema-for := : | name/string |
    {
      "\$schema": OPENAPI-DIALECT,
      "\$defs": {
        "A": {"required": ["kind"], "discriminator": {"propertyName": "kind"}},
        "B": {"allOf": [{"\$ref": "#/\$defs/A"}]},
        "C": {"allOf": [{"\$ref": "#/\$defs/A"}]},
        "D": {"allOf": [{"\$ref": "#/\$defs/B"}, {"\$ref": "#/\$defs/C"}], "required": ["d"]},
      },
      "\$ref": "#/\$defs/$name",
    }
  ["A", "B", "C", "D"].do:
    expect-valid (schema-for.call it) {"kind": "D", "d": 1}
    expect-valid (schema-for.call it) {"kind": "D"} --valid=false
  expect-valid (schema-for.call "B") {"kind": "C"} --valid=false
