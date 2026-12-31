// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

/**
Generates code for schemas, and checks that `from-json` followed by `to-json`
  gives the same JSON again.
*/

import encoding.json
import expect show *
import host
import host.file
import host.pipe
import json-schema
import json-schema.gen as schema-gen

STRING ::= { "type": "string" }
INTEGER ::= { "type": "integer" }
NULL ::= { "type": "null" }

DEFS ::= {
  "Cat": {
    "type": "object",
    "properties": { "purr": { "type": "boolean" } },
    "required": ["purr"],
  },
  "Dog": {
    "type": "object",
    "properties": { "bark": STRING },
    "required": ["bark"],
  },
  "Bird": {
    "type": "object",
    "properties": { "fly": INTEGER },
    "required": ["fly"],
  },
  "Lion": {
    "allOf": [
      { "\$ref": "#/\$defs/Cat" },
      { "type": "object", "properties": { "roar": INTEGER }, "required": ["roar"] },
    ],
  },
  "Untyped": { "properties": { "x": INTEGER } },
  "Color": { "type": "string", "enum": ["red", "green"] },
  "Cats": { "type": "array", "items": { "\$ref": "#/\$defs/Cat" } },
  "Alias": { "\$ref": "#/\$defs/Cat" },
  "Pet": { "oneOf": [{ "\$ref": "#/\$defs/Cat" }, { "\$ref": "#/\$defs/Dog" }] },
  "Winged": { "oneOf": [{ "\$ref": "#/\$defs/Bird" }, { "\$ref": "#/\$defs/Dog" }] },
  "Feline": { "oneOf": [{ "\$ref": "#/\$defs/Cat" }, { "\$ref": "#/\$defs/Lion" }] },
  "Animal": { "oneOf": [{ "\$ref": "#/\$defs/Pet" }, { "\$ref": "#/\$defs/Bird" }] },
  "Shape": { "oneOf": [{ "\$ref": "#/\$defs/Circle" }, { "\$ref": "#/\$defs/Square" }] },
  "Circle": {
    "allOf": [
      { "\$ref": "#/\$defs/Shape" },
      { "type": "object", "properties": { "radius": INTEGER }, "required": ["radius"] },
    ],
  },
  "a": { "\$defs": { "item": { "properties": { "a": INTEGER }, "required": ["a"] } } },
  "b": { "\$defs": { "item": { "properties": { "b": INTEGER }, "required": ["b"] } } },
  "Free": { "type": "object" },
  "Kitten": { "properties": { "purr": { "type": "boolean" }, "age": INTEGER }, "required": ["purr"] },
  "Tiger": { "allOf": [{ "\$ref": "#/\$defs/Alias" }, { "properties": { "a": INTEGER } }] },
  "FreeChild": { "allOf": [{ "\$ref": "#/\$defs/Free" }, { "properties": { "a": INTEGER } }] },
  "AllKeysChild": { "allOf": [{ "\$ref": "#/\$defs/AllKeys" }, { "properties": { "a": INTEGER, "b": INTEGER } }] },
  "AllKeys": { "allOf": [{ "required": ["a"] }, { "required": ["b"] }] },
  "Square": {
    "type": "object",
    "properties": { "width": INTEGER },
    "required": ["width"],
  },
}

CAT ::= { "purr": true }
DOG ::= { "bark": "loud" }
BIRD ::= { "fly": 3 }
LION ::= { "purr": false, "roar": 1 }

ref name/string -> Map:
  return { "\$ref": "#/\$defs/$name" }

// Each entry has a name, the properties of the root object, additional keywords
// for the root object, and the values.
CASES ::= [
  ["ref-without-type", { "p": ref "Untyped" }, {:}, [{ "p": { "x": 1 } }, {:}]],
  ["inline-without-type", { "p": { "properties": { "x": INTEGER } } }, {:}, [{ "p": { "x": 1 } }]],
  ["ref-to-all-of", { "p": ref "Lion" }, {:}, [{ "p": LION }]],
  ["all-of-parent", { "p": ref "Cat", "q": ref "Lion" }, {:}, [{ "p": CAT, "q": LION }]],
  ["ref-to-one-of", { "p": ref "Pet" }, {:}, [{ "p": CAT }, { "p": DOG }, {:}]],
  ["inline-one-of", { "p": { "oneOf": [ref "Cat", ref "Dog"] } }, {:}, [{ "p": CAT }, { "p": DOG }]],
  ["one-of-elements", { "p": { "type": "array", "items": { "oneOf": [ref "Cat", ref "Dog"] } } }, {:},
      [{ "p": [CAT, DOG] }]],
  ["variant-of-two", { "p": ref "Pet", "q": ref "Winged" }, {:}, [{ "p": DOG, "q": DOG }, { "p": CAT, "q": BIRD }]],
  ["nested-one-of", { "p": ref "Animal" }, {:}, [{ "p": CAT }, { "p": BIRD }]],
  ["variant-extends-variant", { "p": ref "Feline" }, {:}, [{ "p": LION }, { "p": CAT }]],
  ["variant-extends-one-of", { "p": ref "Shape" }, {:}, [{ "p": { "radius": 1 } }, { "p": { "width": 2 } }]],
  ["nullable-ref", { "p": { "anyOf": [ref "Cat", NULL] } }, {:}, [{ "p": CAT }, { "p": null }, {:}]],
  ["required-nullable-ref", { "p": { "anyOf": [ref "Cat", NULL] } }, { "required": ["p"] },
      [{ "p": CAT }, { "p": null }]],
  ["nullable-string", { "p": { "anyOf": [STRING, NULL] } }, {:}, [{ "p": "x" }, { "p": null }, {:}]],
  ["nullable-object", { "p": { "type": ["object", "null"], "properties": { "x": INTEGER } } }, {:},
      [{ "p": { "x": 1 } }, { "p": null }]],
  ["nullable-elements", { "p": { "type": "array", "items": { "anyOf": [ref "Cat", NULL] } } }, {:},
      [{ "p": [CAT, null] }]],
  ["string-or-integer", { "p": { "anyOf": [STRING, INTEGER] } }, {:}, [{ "p": "x" }, { "p": 3 }]],
  ["object-or-string", { "p": { "anyOf": [ref "Cat", STRING] } }, {:}, [{ "p": CAT }, { "p": "x" }]],
  ["single-all-of", { "p": { "allOf": [ref "Cat"] } }, {:}, [{ "p": CAT }]],
  ["single-all-of-enum", { "p": { "allOf": [ref "Color"] } }, {:}, [{ "p": "red" }]],
  ["all-of-enum-and-description", { "p": { "allOf": [ref "Color", { "description": "x" }] } }, {:}, [{ "p": "red" }]],
  ["all-of-strings", { "p": { "allOf": [STRING, { "maxLength": 3 }] } }, {:}, [{ "p": "x" }]],
  ["all-of-array", { "p": { "allOf": [ref "Cats", { "minItems": 1 }] } }, {:}, [{ "p": [CAT] }]],
  ["all-of-required", { "p": ref "AllKeys" }, {:}, [{ "p": { "a": 1, "b": 2 } }]],
  ["all-of-parent-without-class", { "p": ref "AllKeysChild" }, {:}, [{ "p": { "a": 1, "b": 2 } }]],
  ["all-of-free-object", { "p": ref "FreeChild" }, {:}, [{ "p": { "a": 1 } }]],
  ["all-of-alias", { "p": ref "Tiger", "q": ref "Cat" }, {:}, [{ "p": { "purr": true, "a": 1 }, "q": CAT }]],
  ["undecidable-variants", { "p": { "type": "array", "items": { "oneOf": [ref "Cat", ref "Kitten"] } } }, {:},
      [{ "p": [CAT, { "purr": true, "age": 1 }] }]],
  ["variants-with-same-name", { "p": { "oneOf": [ref "a/\$defs/item", ref "b/\$defs/item"] } }, {:},
      [{ "p": { "a": 1 } }, { "p": { "b": 2 } }]],
  ["ref-to-array", { "p": ref "Cats" }, {:}, [{ "p": [CAT, CAT] }]],
  ["ref-to-ref", { "p": ref "Alias" }, {:}, [{ "p": CAT }]],
  ["null-type", { "p": NULL }, {:}, [{ "p": null }]],
  ["free-object", { "p": { "type": "object" } }, {:}, [{ "p": { "a": [1] } }]],
  ["untyped-map", { "p": { "additionalProperties": ref "Cat" } }, {:}, [{ "p": { "a": CAT } }]],
  ["additional-true", { "p": { "type": "object", "additionalProperties": true } }, {:}, [{ "p": { "a": 1 } }]],
  ["prefix-items", { "p": { "type": "array", "prefixItems": [STRING, INTEGER] } }, {:}, [{ "p": ["a", 1] }]],
  ["if-then", { "p": INTEGER }, { "if": { "required": ["p"] }, "then": { "required": ["q"] } }, [{ "p": 1 }]],
  ["dependent-schemas", { "p": INTEGER }, { "dependentSchemas": { "p": { "required": ["q"] } } }, [{ "p": 1 }]],
  ["to-json-property", { "to-json": STRING }, {:}, [{ "to-json": "x" }]],
]

main args/List:
  toit := args[0]
  host.with-tmp-directory "/tmp/gen-round-trip-test-": | tmp-dir |
    imports := ["import encoding.json", "import expect show *"]
    checks := ["main:"]
    CASES.do: | entry/List |
      name/string := entry[0]
      schema := {
        "type": "object",
        "\$defs": DEFS,
        "properties": entry[1],
      }
      entry[2].do: | key value | schema[key] = value
      files := schema-gen.gen [json-schema.build schema] --module="$(name).toit"
      files.do: | filename/string code/string |
        file.write-contents --path="$tmp-dir/$filename" code
      imports.add "import .$name as $name"
      entry[3].do: | value/Map |
        // Encode twice to get a string literal.
        literal := (json.stringify (json.stringify value)).replace --all "\$" "\\\$"
        checks.add "  json-equals $literal (($(name).Root.from-json (json.parse $literal)).to-json)"
    main-code := """
      $(imports.join "\n")

      json-equals expected/string actual/Map:
        expect-structural-equals (json.parse expected) actual

      $(checks.join "\n")
      """
    main-path := "$tmp-dir/main.toit"
    file.write-contents --path=main-path main-code
    exit-code := pipe.run-program toit "run" main-path
    expect (exit-code == 0) --message="Round trips failed"
