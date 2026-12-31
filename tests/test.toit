// Copyright (C) 2025 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import cli
import encoding.json
import host.file
import host.directory

import json-schema
import json-schema.resource-loader as json-schema

import encoding.url

total-counter := 0
success-counter := 0
expected-fail-counter := 0
unexpected-succeed-counter := 0

/** The version of the specification that we test. */
VERSION ::= 2020

class TestLoader extends json-schema.HttpResourceLoader:
  external-schemas/Map

  constructor .external-schemas:

  load url/string:
    return external-schemas.get url --if-absent=: super url

main args:
  cmd := cli.Command "test"
      --options=[
        cli.Option "expected-failures"
            --help="Path to a file with expected failures."
      ]
      --rest=[
        cli.Option "tests"
            --help="Path to a directory containing tests."
            --type="directory-or-file"
            --required,
      ]
      --run=:: | invocation/cli.Invocation |
        run invocation
  cmd.run args

run invocation/cli.Invocation:
  tests/string := invocation["tests"]

  expected-failures-path := invocation["expected-failures"]
  expected-failures/Map := ?
  if expected-failures-path:
    fail-contents := file.read-contents expected-failures-path
    expected-failures = json.decode fail-contents
  else:
    expected-failures = {:}

  if file.is-file tests:
    run-test-file tests --expected-failures=expected-failures
  else:
    stream := directory.DirectoryStream tests
    while entry := stream.next:
      file-path := "$tests/$entry"
      if file.is-file file-path:
        run-test-file file-path --expected-failures=expected-failures
    stream.close
  print "Success: $success-counter/$total-counter ($expected-fail-counter expected failures)"
  if unexpected-succeed-counter > 0:
    print "Unexpected successes: $unexpected-succeed-counter"

  if unexpected-succeed-counter > 0 or (success-counter + expected-fail-counter) < total-counter:
    exit 1
  else:
    exit 0

/**
Whether a test case with the given $compatibility applies to $VERSION.

See the README of the test suite.
*/
is-compatible compatibility/string? -> bool:
  if not compatibility: return true
  result := true
  (compatibility.split ",").do: | constraint/string |
    version := int.parse ((constraint.trim --left "<").trim --left "=")
    if constraint.starts-with "<=": result = VERSION <= version
    else if constraint.starts-with "=": result = VERSION == version
    else: result = VERSION >= version
    if VERSION <= version: return result
  return result

run-test-file file-path/string --expected-failures/Map:
  test-json := json.decode (file.read-contents file-path)
  already-printed := false
  run-tests test-json["tests"]
      --expected-failures=(expected-failures.get file-path or {:})
      --print-header=:
        if not already-printed:
          already-printed = true
          print "Running $file-path"

run-tests test-json/List
    --expected-failures/Map
    [--print-header]:
  test-json.do: | entry/Map |
    if not is-compatible (entry.get "compatibility"): continue.do
    // By default, the format is only an annotation.
    if (entry.get "tags" --if-absent=: []).contains "format-assertion": continue.do
    resource-loader := TestLoader (entry.get "externalSchemas" --if-absent=: {:})
    suite-expected-failures := expected-failures.get entry["description"] or {:}
    total-counter += entry["tests"].size

    already-printed-suite := false
    print-suite := :
      if not already-printed-suite:
        already-printed-suite = true
        print-header.call
        print "  Running suite '$entry["description"]'"
    schema/json-schema.JsonSchema? := null
    exception := catch --trace:
      schema = json-schema.build entry["schema"] --resource-loader=resource-loader
    if exception:
      print-suite.call
      print "    Suite schema construction failed: $exception"
      entry["tests"].do: | test/Map |
        if suite-expected-failures.get test["description"]: expected-fail-counter++
      continue.do
    entry["tests"].do: | test/Map |
      expected-to-fail := suite-expected-failures.get test["description"] --if-absent=: false
      result/json-schema.Result? := null
      test-exception := catch --trace:
        result = schema.validate test["data"] --collect-annotations --no-collect-all-errors
      is-valid := result ? result.is-valid : false
      if test-exception: is-valid = not test["valid"]
      if test["valid"] == is-valid: success-counter++
      if test["valid"] != is-valid:
        print-suite.call
        print "    Running test '$test["description"]'"
        print "      Test result: $is-valid - $(test["valid"] == result ? "OK" : "FAIL")"
        // json-value := result.to-json --structure-kind=json-schema.Result.STRUCTURE-BASIC
        // print (json.stringify json-value)
        if expected-to-fail:
          print "      Expected to fail"
          expected-fail-counter++
      else if expected-to-fail:
        print-suite.call
        print "    Running test $test["description"]"
        print "      Test unexpectedly succeeded"
        unexpected-succeed-counter++
