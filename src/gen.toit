// Copyright (C) 2025 Toit contributors.
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file.

import encoding.url as url-encoder
import toit-gen
import toit-gen.namer
import json-pointer show JsonPointer

import .action
import .json-schema
import .schema
import .store_
import .uri

class ClassManager:
  // The public toit-gen target for each schema URI. For schemas that are used
  // as allOf $ref parents this is an interface; otherwise it's a regular class.
  classes/Map ::= {:}  // From UriReference to toit-gen.Class.
  // Private impl class for schemas whose public face is an interface.
  impl-classes/Map ::= {:}  // From UriReference to toit-gen.Class.
  // TODO(florian): "any" shouldn't be a core class.
  any-class/toit-gen.Class ::= toit-gen.Class.core "any"
  list-class/toit-gen.Class ::= toit-gen.Class.core "List"
  map-class/toit-gen.Class ::= toit-gen.Class.core "Map"
  bool-class/toit-gen.Class ::= toit-gen.Class.core "bool"
  int-class/toit-gen.Class ::= toit-gen.Class.core "int"
  num-class/toit-gen.Class ::= toit-gen.Class.core "num"
  string-class/toit-gen.Class ::= toit-gen.Class.core "string"

  constructor --class-seed/Map?={:}:
    if class-seed:
      class-seed.do: | url/UriReference name/string |
        class-name := namer.toit-class-name name
        clazz := toit-gen.Class class-name --kind=toit-gen.Class.CLASS
        // Fix the name (instead of leaving it as a preferred name), so that
        // seeded names win collisions with auto-derived names in toit-gen's
        // naming phase.
        clazz.name = class-name
        classes[url] = clazz

  /**
  Returns the toit-gen class for the schema at $url, creating it if needed.

  The $name is a preferred name; collisions are resolved by toit-gen's
    naming phase.
  */
  use-class url/UriReference name/string --as-interface/bool=false --is-union/bool=false -> toit-gen.Class:
    if is-union:
      existing := classes.get url
      if existing and existing.kind == toit-gen.Class.INTERFACE: return existing
      preferred := existing ? existing.preferred-name : name
      union := toit-gen.Class preferred --kind=toit-gen.Class.INTERFACE
      // Replace the class that was created for the class-seed, but keep its name.
      if existing: union.name = existing.name
      classes[url] = union
      return union

    if classes.contains url:
      return classes[url]

    if not as-interface:
      clazz := toit-gen.Class name --kind=toit-gen.Class.CLASS
      classes[url] = clazz
      return clazz

    itf := toit-gen.Class name --kind=toit-gen.Class.INTERFACE
    classes[url] = itf
    // The private impl class. Toit treats names ending with "_" as private
    // to the file; toit-gen appends the "_" for private classes. Hyphenate
    // the suffix so toit-gen's PascalCase namer recognises "Impl" as a
    // separate word ("AImpl_" instead of "Aimpl_").
    impl := toit-gen.Class "$(name)-Impl" --kind=toit-gen.Class.CLASS --is-private
    impl-classes[url] = impl
    return itf

  operator [] url/UriReference -> toit-gen.Class?:
    return classes.get url

  /**
  Returns the impl class for $url if the schema's public face is an interface,
    else the public class itself. Generation methods (gen-fields_,
    gen-class) target this class.
  */
  target-class url/UriReference -> toit-gen.Class?:
    return impl-classes.get url --if-absent=: classes.get url

/**
A no-op base class for $ActionVisitor.

Subclasses override only the visit methods they care about.
*/
class BaseActionVisitor implements ActionVisitor:
  visit-Ref _/Ref -> none:
  visit-X-Of _/X-Of -> none:
  visit-Not _/Not -> none:
  visit-IfThenElse _/IfThenElse -> none:
  visit-DependentSchemas _/DependentSchemas -> none:
  visit-Properties _/Properties -> none:
  visit-PropertyNames _/PropertyNames -> none:
  visit-Contains _/Contains -> none:
  visit-Type _/Type -> none:
  visit-Enum _/Enum -> none:
  visit-Const _/Const -> none:
  visit-NumComparison _/NumComparison -> none:
  visit-StringLength _/StringLength -> none:
  visit-ArrayLength _/ArrayLength -> none:
  visit-UniqueItems _/UniqueItems -> none:
  visit-Required _/Required -> none:
  visit-ObjectSize _/ObjectSize -> none:
  visit-Items _/Items -> none:
  visit-Pattern _/Pattern -> none:
  visit-DependentRequired _/DependentRequired -> none:
  visit-UnevaluatedProperties _/UnevaluatedProperties -> none:
  visit-UnevaluatedItems _/UnevaluatedItems -> none:
  visit-Annotation _/Annotation -> none:
  visit-Format _/Format -> none:
  visit-Discriminator _/Discriminator -> none:

class CollectRefTargetsVisitor extends BaseActionVisitor:
  ref-targets/Set ::= {}  // Of Schema.
  visited/Set ::= {}  // Of Schema.

  visit schema/Schema -> none:
    if visited.contains schema: return
    visited.add schema
    schema.actions.do: | action/Action |
      action.accept this

  visit-Ref ref/Ref -> none:
    if ref.is-dynamic: throw "UNIMPLEMENTED"
    ref-targets.add ref.target
    visit ref.target

  visit-X-Of x-of/X-Of -> none:
    x-of.subschemas.do: | schema/Schema |
      visit schema

  visit-IfThenElse if-then-else/IfThenElse -> none:
    visit if-then-else.condition-subschema
    if if-then-else.then-subschema: visit if-then-else.then-subschema
    if if-then-else.else-subschema: visit if-then-else.else-subschema

  visit-DependentSchemas dependent-schemas/DependentSchemas -> none:
    dependent-schemas.subschemas.do: | _ schema/Schema |
      visit schema

  visit-Properties properties/Properties -> none:
    if properties.properties:
      properties.properties.do: | _ schema/Schema |
        visit schema
    if properties.additional:
      ref-targets.add properties.additional
      visit properties.additional

  visit-Items items/Items -> none:
    if items.prefix-items and not items.prefix-items.is-empty:
      items.prefix-items.do: | schema/Schema |
        visit schema
    if items.items: visit items.items

  visit-UnevaluatedProperties unevaluated-properties/UnevaluatedProperties -> none:
    visit unevaluated-properties.subschema

  visit-UnevaluatedItems unevaluated-items/UnevaluatedItems -> none:
    visit unevaluated-items.subschema

  visit-Discriminator discriminator/Discriminator -> none:
    if discriminator.resolved-mapping:
      discriminator.resolved-mapping.do --values: | schema/Schema |
        visit schema

/**
A visitor that assigns names to schemas.

Each schema gets a name that could be used as a Toit class name.
Many of these names won't be used, especially the names of
  schemas that represent primitive types.
*/
class NameVisitor extends BaseActionVisitor:
  current-class-name/string? := null
  class-manager/ClassManager
  needs-interface_/Set  // Of UriReference. Schemas to materialise as interfaces.

  unions_/Set  // Of UriReference. Unions are interfaces without implementation.

  constructor .class-manager --needs-interface/Set --unions/Set:
    needs-interface_ = needs-interface
    unions_ = unions

  visit schema/Schema [--if-no-name] -> none:
    // Try to guess the name from the URL.
    url := schema.absolute-location
    fragment := url.fragment
        ? url-encoder.decode url.fragment
        : ""
    segments := (fragment.split "/").filter: it != ""
    name := segments.is-empty
        ? if-no-name.call
        : segments.last
    visit schema --name=name

  visit schema/Schema --nested-name/string -> none:
    url := schema.absolute-location
    name/string := ?
    if nested-name == "":
      if not current-class-name: throw "Unable to name schema at $url"
      name = current-class-name
    else:
      name = current-class-name
          ? "$current-class-name-$nested-name"
          : nested-name
    visit schema --name=name

  visit schema/Schema --name/string -> none:
    url := schema.absolute-location
    old-name := current-class-name
    as-interface := needs-interface_.contains url
    is-union := unions_.contains url
    clazz := class-manager.use-class url name --as-interface=as-interface --is-union=is-union
    current-class-name = clazz.preferred-name
    schema.actions.do: | action/Action |
      action.accept this
    current-class-name = old-name

  visit-X-Of x-of/X-Of -> none:
    x-of.subschemas.do: | schema/Schema |
      visit schema --nested-name=""

  visit-IfThenElse if-then-else/IfThenElse -> none:
    visit if-then-else.condition-subschema --nested-name=""
    if if-then-else.then-subschema: visit if-then-else.then-subschema --nested-name=""
    if if-then-else.else-subschema: visit if-then-else.else-subschema --nested-name=""

  visit-DependentSchemas dependent-schemas/DependentSchemas -> none:
    dependent-schemas.subschemas.do: | _ schema/Schema |
      visit schema --nested-name=""

  visit-Properties properties/Properties -> none:
    if properties.properties:
      properties.properties.do: | prop-name/string schema/Schema |
        visit schema --nested-name=prop-name
    if properties.additional:
      visit properties.additional --nested-name="Value"

  visit-Items items/Items -> none:
    if items.items:
      visit items.items --nested-name="Element"

class QualifiedType_:
  uri/UriReference?  // The JSON-Schema URL of the type, or null if Core.
  clazz/toit-gen.Class

  constructor .clazz --.uri=null:

class SchemaType:
  schema/Schema
  one-of/X-Of? := null
  all-of/X-Of? := null
  any-of/X-Of? := null
  properties/Properties? := null
  required/Required? := null
  items/Items? := null
  ref/Ref? := null
  type/Type? := null
  description-annotation/Annotation? := null
  discriminator/Discriminator? := null
  // The URLs of unions that are kept as JSON, as their variants can't be distinguished.
  undecidable-unions_/Set

  constructor .schema --undecidable-unions/Set={}:
    undecidable-unions_ = undecidable-unions
    builder := SchemaTypeBuilder_ this
    schema.actions.do: | action/Action |
      action.accept builder

  url -> UriReference:
    return schema.absolute-location

  type-of_ schema/Schema -> SchemaType:
    return SchemaType schema --undecidable-unions=undecidable-unions_

  /**
  The schema that determines the type of this schema, or null if it has its own.

  Schemas can refer to another schema with a `$ref`, with an `allOf` that has only
    one entry, or with an `anyOf` or `oneOf` whose only other entry is "null".

  The $on-stack set has the URLs of unions that are already being looked at.
  */
  alias-target --on-stack/Set={} -> SchemaType?:
    if ref: return type-of_ ref.target
    if type or properties: return null
    if all-of:
      if all-of.subschemas.size != 1 or any-of or one-of: return null
      sub := type-of_ all-of.subschemas.first
      // If the entry has a class, then this schema has its own one, too.
      return (sub.is-object --on-stack=on-stack) ? null : sub
    variants := non-null-variants_
    if variants.size == 1 and allows-null-variant_: return variants.first
    return null

  /** The schema that is reached by following $alias-target. */
  resolved -> SchemaType:
    result := this
    while alias := result.alias-target: result = alias
    return result

  /** The variants of an `anyOf` or `oneOf` that aren't "null". */
  non-null-variants_ -> List:
    x-of := one-of or any-of
    if not x-of: return []
    variants := x-of.subschemas.map: type-of_ it
    return variants.filter: | variant/SchemaType | not variant.is-null_

  allows-null-variant_ -> bool:
    x-of := one-of or any-of
    return x-of != null and (x-of.subschemas.any: (type-of_ it).is-null_)

  is-null_ -> bool:
    return type != null and type.types == ["null"]

  /**
  Whether this schema is an `anyOf` or `oneOf` where all variants have their own class.

  Other combinations, for example a choice between strings and integers, can't be
    represented as a class.
  */
  is-union --on-stack/Set={} -> bool:
    if not one-of and not any-of: return false
    if undecidable-unions_.contains url: return false
    // A variant may use the union in its own `allOf`.
    if on-stack.contains url: return true
    if alias-target --on-stack=on-stack: return false
    variants := non-null-variants_
    if variants.is-empty: return false
    on-stack.add url
    result := variants.every: | variant/SchemaType |
      variant.ref
          and (variant.is-object --on-stack=on-stack)
          and not (variant.is-map --on-stack=on-stack)
    on-stack.remove url
    return result

  /**
  The schema's effective type for code generation purposes.

  Returns the single type when there is one, or the single non-null type
    when the schema's `type` keyword is `["T","null"]` (treated as nullable T).
  Returns "null" if the schema's only declared type is "null".
  Returns null when the schema declares multiple non-null types or no type.
  */
  effective-type -> string?:
    alias := alias-target
    if alias: return alias.effective-type
    if not type: return null
    non-null := type.types.filter: it != "null"
    if non-null.is-empty:
      return type.types.contains "null" ? "null" : null
    if non-null.size == 1: return non-null.first
    return null

  /**
  Whether the schema permits null with its `type`, `anyOf` or `oneOf` keyword.
  */
  is-type-nullable -> bool:
    if allows-null-variant_ and (not type or type.types.contains "null"): return true
    alias := alias-target
    if alias: return alias.is-type-nullable
    if not type: return false
    return type.types.contains "null"

  /**
  Whether the schema's `type` keyword is a union of numeric types (and possibly null).
  */
  is-numeric-union -> bool:
    alias := alias-target
    if alias: return alias.is-numeric-union
    if not type: return false
    non-null := type.types.filter: it != "null"
    if non-null.size < 2: return false
    return non-null.every: it == "integer" or it == "number"

  is-map --on-stack/Set={} -> bool:
    alias := alias-target --on-stack=on-stack
    if alias: return alias.is-map --on-stack=on-stack
    if all-of or (is-union --on-stack=on-stack): return false
    if properties:
      if properties.properties: return false
    else if not type:
      return false
    return not type or effective-type == "object"

  is-typed-map -> bool:
    if not is-map or not properties: return false
    additional := properties.additional
    return additional != null and additional.json-value is not bool

  type class-manager/ClassManager -> QualifiedType_:
    on-stack := {url}
    current-type := this
    while alias := current-type.alias-target:
      current-type = alias
      if on-stack.contains current-type.url:
        // Circular reference.
        return QualifiedType_ class-manager.any-class
      on-stack.add current-type.url
    if not identical current-type this: return current-type.type class-manager
    type-string := effective-type
    if type-string:
      if type-string == "null":
        return QualifiedType_ class-manager.any-class
      if type-string == "boolean":
        return QualifiedType_ class-manager.bool-class
      if type-string == "object":
        if is-map: return QualifiedType_ class-manager.map-class
        return QualifiedType_ class-manager[url] --uri=url
      if type-string == "array":
        return QualifiedType_ class-manager.list-class
      if type-string == "number":
        return QualifiedType_ class-manager.num-class
      if type-string == "string":
        return QualifiedType_ class-manager.string-class
      if type-string == "integer":
        return QualifiedType_ class-manager.int-class
    if is-numeric-union:
      return QualifiedType_ class-manager.num-class
    if is-map: return QualifiedType_ class-manager.map-class
    if is-object: return QualifiedType_ class-manager[url] --uri=url
    return QualifiedType_ class-manager.any-class

  is-primitive -> bool:
    type-string := effective-type
    if not type-string: return is-numeric-union
    return type-string == "null" or
        type-string == "boolean" or
        type-string == "number" or
        type-string == "string" or
        type-string == "integer"

  /** Whether the schema is represented by a generated class or by a map. */
  is-object --on-stack/Set={} -> bool:
    alias := alias-target --on-stack=on-stack
    if alias: return alias.is-object --on-stack=on-stack
    if type: return effective-type == "object"
    if properties or (is-union --on-stack=on-stack): return true
    if not all-of or on-stack.contains url: return false
    // Something like a string with an additional 'maxLength' isn't an object.
    on-stack.add url
    result := all-of.subschemas.any: (type-of_ it).is-object --on-stack=on-stack
    on-stack.remove url
    return result

  convert-from-json expr/toit-gen.Expression --nullable/bool=false -> toit-gen.Expression
      --class-manager/ClassManager
      [--gen-ref]
  :
    alias := alias-target
    if alias:
      return alias.convert-from-json expr
          --nullable=nullable
          --class-manager=class-manager
          --gen-ref=gen-ref
    if effective-type == "array" and items and items.items:
      element-type := type-of_ items.items
      if not element-type.is-primitive:
        it-def := toit-gen.VarDefinition.it
        it-ref := toit-gen.Ref it-def
        element-conversion := element-type.convert-from-json it-ref
            --nullable=element-type.is-type-nullable
            --class-manager=class-manager
            --gen-ref=gen-ref
        block := toit-gen.Block --parameters=[it-def]
            toit-gen.Statement element-conversion
        return wrap-null-safe_ expr (toit-gen.Call expr "map" --arguments=[block]) --nullable=nullable
    if not is-object: return expr
    if is-typed-map:
      value-type := type-of_ properties.additional
      value-def := toit-gen.VarDefinition.parameter "v"
      value-ref := toit-gen.Ref value-def
      element-conversion := value-type.convert-from-json value-ref
          --nullable=value-type.is-type-nullable
          --class-manager=class-manager
          --gen-ref=gen-ref
      block := toit-gen.Block --parameters=[toit-gen.VarDefinition.ignored, value-def]
          toit-gen.Statement element-conversion
      return wrap-null-safe_ expr (toit-gen.Call expr "map" --arguments=[block]) --nullable=nullable
    if is-map:
      map-ref/toit-gen.Ref := gen-ref.call this
      return wrap-null-safe_ expr (toit-gen.As expr map-ref) --nullable=nullable
    self-ref/toit-gen.Ref := gen-ref.call this
    call := toit-gen.Call self-ref "from-json" --arguments=[expr]
    return wrap-null-safe_ expr call --nullable=nullable

  /**
  Converts an expression to its JSON representation.

  Returns the expression unchanged for primitives, or wraps it in a
    `.to-json` call for objects and typed arrays.

  When $nullable is true, the result is guarded by a null check so the
    conversion is skipped (and the whole expression evaluates to null) when
    $expr is null.
  */
  convert-to-json expr/toit-gen.Expression --nullable/bool=false -> toit-gen.Expression:
    alias := alias-target
    if alias: return alias.convert-to-json expr --nullable=nullable
    if effective-type == "array" and items and items.items:
      element-type := type-of_ items.items
      if not element-type.is-primitive:
        it-def := toit-gen.VarDefinition.it
        it-ref := toit-gen.Ref it-def
        element-conversion := element-type.convert-to-json it-ref
            --nullable=element-type.is-type-nullable
        block := toit-gen.Block --parameters=[it-def]
            toit-gen.Statement element-conversion
        return wrap-null-safe_ expr (toit-gen.Call expr "map" --arguments=[block]) --nullable=nullable
    if not is-object: return expr
    if is-typed-map:
      value-type := type-of_ properties.additional
      value-def := toit-gen.VarDefinition.parameter "v"
      value-ref := toit-gen.Ref value-def
      element-conversion := value-type.convert-to-json value-ref
          --nullable=value-type.is-type-nullable
      block := toit-gen.Block --parameters=[toit-gen.VarDefinition.ignored, value-def]
          toit-gen.Statement element-conversion
      return wrap-null-safe_ expr (toit-gen.Call expr "map" --arguments=[block]) --nullable=nullable
    if is-map: return expr
    return wrap-null-safe_ expr (toit-gen.Call expr "to-json") --nullable=nullable

/**
Wraps $converted in a null check on $expr when $nullable.

For nullable fields the JSON value (or the field itself) may be null, in
  which case we must skip the recursive `from-json` / `to-json` walk.
*/
wrap-null-safe_ expr/toit-gen.Expression converted/toit-gen.Expression --nullable/bool -> toit-gen.Expression:
  if not nullable: return converted
  null-lit := toit-gen.Literal null
  return toit-gen.Ternary
      (toit-gen.Binary expr "==" null-lit)
      null-lit
      converted

/**
Populates a $SchemaType's fields by visiting the source schema's actions.
*/
class SchemaTypeBuilder_ extends BaseActionVisitor:
  target/SchemaType

  constructor .target:

  visit-Ref action/Ref -> none:
    target.ref = action

  visit-X-Of x-of/X-Of -> none:
    if x-of.kind == X-Of.ALL-OF: target.all-of = x-of
    else if x-of.kind == X-Of.ANY-OF: target.any-of = x-of
    else if x-of.kind == X-Of.ONE-OF: target.one-of = x-of
    else: unreachable

  visit-Properties action/Properties -> none:
    target.properties = action

  visit-Type action/Type -> none:
    target.type = action

  visit-Required action/Required -> none:
    target.required = action

  visit-Items action/Items -> none:
    target.items = action

  visit-Annotation action/Annotation -> none:
    if action.keyword == "description" and action.value is string:
      target.description-annotation = action

  visit-Discriminator action/Discriminator -> none:
    target.discriminator = action

/**
Read-only lookup of classes generated by $populate.

$lookup-by-uri returns the $toit-gen.Class to use as a type reference for
  the schema at the given URI, or null if the schema is primitive (no class
  is generated for primitives).
*/
class Models:
  uri-to-class_/Map  // From UriReference to toit-gen.Class.

  constructor .uri-to-class_:

  lookup-by-uri uri/UriReference -> toit-gen.Class?:
    return uri-to-class_.get uri

  lookup schema/Schema -> toit-gen.Class?:
    return lookup-by-uri schema.absolute-location

/**
Generates classes for $schemas into $program, routing each class to a
  library chosen by $library-for-uri.

$library-for-uri receives a schema's absolute URI and must return the
  $toit-gen.Library that the generated class should be added to. The library
  must already belong to $program.

$class-seed lets callers pre-name schemas whose auto-derived name is not
  useful (e.g. inline OpenAPI schemas at locations like
  `#/paths/.../requestBody/content/application~1json/schema`, where the
  JSON-pointer-derived name would be "schema"). The map is keyed by a
  schema's absolute URI; values are preferred class names. Names that
  collide with auto-derived names are disambiguated automatically.

Returns a $Models facade for looking up the generated classes by URI.

Cross-library references generate imports automatically. The caller is
  responsible for adding the libraries to $program before calling.
*/
populate program/toit-gen.Program schemas/List
    --library-for-uri/Lambda
    --class-seed/Map?=null -> Models:
  if schemas.is-empty:
    throw "populate requires at least one schema"
  generator := Generator_ program
      --library-for-uri=library-for-uri
      --class-seed=class-seed
  generator.run schemas
  return generator.models

/**
Convenience wrapper around $populate for the single-library case.

Builds a fresh $toit-gen.Program with one $toit-gen.Library at $module,
  calls $populate, and returns the rendered file map (filename → source).
*/
gen schemas/List --module/string="schema.toit" -> Map:
  if schemas.is-empty:
    throw "gen requires at least one schema"
  program := toit-gen.Program
  library := toit-gen.Library module
  program.libraries.add library
  populate program schemas --library-for-uri=:: library
  return program.gen --in-memory

/**
Per-run state for a single $populate invocation. Private impl detail.
*/
class Generator_:
  program/toit-gen.Program
  library-for-uri_/Lambda
  done/Set ::= {}
  class-manager/ClassManager
  schema-types_/Map ::= {:}  // From UriReference to SchemaType.
  // Schemas that appear as $ref-target in some allOf list. These get a public
  // interface plus a private impl class.
  needs-interface_/Set ::= {}  // Of UriReference.
  // Maps oneOf variant schema URLs to the URLs of all oneOf schemas they are in.
  one-of-parents_/Map ::= {:}  // From UriReference to Set of UriReference.
  // Maps oneOf schema URLs to their discriminator property name.
  one-of-discriminator_/Map ::= {:}  // From UriReference to string.
  // Maps oneOf schema URLs to discriminator value → variant URL.
  one-of-mapping_/Map ::= {:}  // From UriReference to Map<string, UriReference>.
  // The URLs of unions that are kept as JSON.
  undecidable-unions_/Set ::= {}  // Of UriReference.
  // Maps schema URLs to Schema objects (populated during run).
  schema-by-url_/Map ::= {:}  // From UriReference to Schema.
  // Per-library generation state, keyed by toit-gen.Library identity.
  library-gens_/Map ::= {:}  // From toit-gen.Library to LibraryGen.
  // Maps each generated class URI to the toit-gen.Library it lives in.
  // Used by LibraryGen.gen-import_ to emit cross-library imports.
  library-of-class_/Map ::= {:}  // From UriReference to toit-gen.Library.

  constructor .program --library-for-uri/Lambda --class-seed/Map?=null:
    library-for-uri_ = library-for-uri
    class-manager = ClassManager --class-seed=class-seed

  /**
  Returns a (cached) $SchemaType for $schema.

  Avoids reconstructing $SchemaType objects (each one re-runs the action visitor).
  */
  schema-type schema/Schema -> SchemaType:
    return schema-types_.get schema.absolute-location --init=:
      SchemaType schema --undecidable-unions=undecidable-unions_

  /**
  Returns a $Models facade over the classes this run generated.

  The class-manager's classes also hold entries for schemas that NameVisitor
    reserved a name for but that were never materialised (primitives, pure
    \$ref schemas, type:array). Only classes that ended up in a library are
    included — otherwise lookup callers could hold a stub whose `name` is
    never assigned.
  */
  models -> Models:
    generated := class-manager.classes.filter: | url _ |
      library-of-class_.contains url
    return Models generated

  gen-type type/SchemaType -> QualifiedType_:
    result := type.type class-manager

    if done.contains type.url:
      return result
    done.add type.url

    alias := type.alias-target
    if alias:
      gen-type (schema-type alias.schema)
      return result

    if not type.is-object or type.is-map:
      return result

    library-gen := library-gen-for-url_ type.url
    library-gen.gen-class type
    return result

  run schemas/List -> none:
    // TODO(florian): handle dynamic refs.
    // We need to collect all dynamic refs, and all the resource-uris.
    // Then extract the possible target schemas from the store.
    store := (schemas.first as JsonSchema).store_

    ref-visitor := CollectRefTargetsVisitor
    schemas.do: | schema/JsonSchema |
      // Not really a target, but this way we have all
      // transitive schemas we need.
      ref-visitor.ref-targets.add schema.schema
      ref-visitor.visit schema.schema

    reffed := ref-visitor.ref-targets.to-list
    reffed.sort: | a/Schema b/Schema |
      a.absolute-location.to-string.compare-to b.absolute-location.to-string

    // Build URL → Schema lookup.
    reffed.do: | schema/Schema |
      schema-by-url_[schema.absolute-location] = schema

    // Identify schemas referenced as allOf parents — they must be generated
    // as interfaces so descendants can declare type compatibility via
    // `implements`. (Toit only supports single-inheritance for both classes
    // and interfaces, so multi-parent allOf can't fit any inheritance chain.)
    reffed.do: | schema/Schema |
      type := schema-type schema
      if type.all-of:
        type.all-of.subschemas.do: | sub/Schema |
          sub-type := schema-type sub
          if sub-type.ref:
            parent := sub-type.resolved
            // A parent without its own class doesn't get an interface either.
            if parent.is-object and not parent.is-map: needs-interface_.add parent.url

    // Unions don't need to be referenced: they can also be used directly as the
    // schema of a property, of list elements, or of map values.
    unions := ref-visitor.visited.filter: | schema/Schema | (schema-type schema).is-union
    // If the variants of a union without a name can't be distinguished, keep its
    // values as JSON. For the other ones $LibraryGen.gen-one-of-base_ throws.
    unions = unions.filter: | schema/Schema |
      type := schema-type schema
      is-decidable := type.discriminator
          or ref-visitor.ref-targets.contains schema
          or (order-variants_ (type.non-null-variants_.map: it.resolved) --if-undecidable=: null) != null
      if not is-decidable: undecidable-unions_.add type.url
      is-decidable
    union-urls := {}
    unions.do: | schema/Schema | union-urls.add schema.absolute-location

    name-visitor := NameVisitor class-manager
        --needs-interface=needs-interface_
        --unions=union-urls
    reffed.do: | schema/Schema |
      name-visitor.visit schema --if-no-name=: "Root"

    // At this point the namer has assigned names to all schemas.
    // The 'type-names' map represents the actual type name we use for
    // each schema. Differences arise when a schema has a '$ref', or
    // if a schema represents a primitive type.

    // Track oneOf/anyOf: map variants to their parents.
    // anyOf is treated identically to oneOf for code generation.
    unions.do: | schema/Schema |
      type := schema-type schema
      parent-url := schema.absolute-location
      mapping := {:}
      add-variant := : | value/string variant/SchemaType |
        target-url := variant.resolved.url
        mapping[value] = target-url
        (one-of-parents_.get target-url --init=: {}).add parent-url
      if type.discriminator:
        one-of-discriminator_[parent-url] = type.discriminator.property
      if type.discriminator and type.discriminator.resolved-mapping:
        type.discriminator.resolved-mapping.do: | value/string target/Schema |
          add-variant.call value (schema-type target)
      else:
        // Without discriminator the values are only used as keys. The names of
        // the classes aren't unique: '#/$defs/a/$defs/item' and
        // '#/$defs/b/$defs/item' have the same one.
        type.non-null-variants_.do: | variant/SchemaType |
          add-variant.call variant.ref.target.absolute-location.to-string variant
      one-of-mapping_[parent-url] = mapping

    reffed.do: | schema/Schema |
      type := schema-type schema
      gen-type type

  /**
  Orders the variants of a discriminator-less oneOf for heuristic dispatch.

  Dispatch tests the variants in the returned order; a variant matches when
    the input contains all of the variant's required properties.

  Variants are peeled off in rounds: a variant is peeled when no other
    remaining variant declares a superset of its required properties — an
    input belonging to a variant that is checked later can then never
    contain all of the peeled variant's required properties. Since peeling
    repeats on the remaining variants, a variant only needs to be
    distinguishable from the variants checked after it. In particular a
    variant whose required set is a strict subset of another's is simply
    checked after the other one.

  Calls $if-undecidable when a round cannot peel any variant: the remaining
    variants are not statically distinguishable (e.g. two variants with the
    same required properties).

  The $variant-types are of type $SchemaType. Returns a list of $OneOfVariant_
    in dispatch order.
  */
  order-variants_ variant-types/List [--if-undecidable] -> List?:
    variants := variant-types.map: | variant-type/SchemaType |
      required := required-set_ variant-type
      declared := {}
      declared.add-all required
      collect-property-names-recursive_ variant-type --result=declared --seen={}
      OneOfVariant_ variant-type.url --required=required --declared=declared

    ordered := []
    remaining := variants
    while not remaining.is-empty:
      peeled := remaining.filter: | variant/OneOfVariant_ |
        remaining.every: | other/OneOfVariant_ |
          // Note that 'identical' skips the variant itself, but not other
          // variants that happen to have equal sets.
          (identical variant other) or not (is-subset_ variant.required other.declared)
      if peeled.is-empty: return if-undecidable.call remaining
      ordered.add-all peeled
      remaining = remaining.filter: | variant/OneOfVariant_ |
        not (peeled.any: identical it variant)
    return ordered

  /**
  Walks $type's allOf chain transitively and adds every property name it
    encounters to $result. Used to compute the set of members an interface
    inherits via `extends` (so the interface body can skip redeclaring them).

  The $seen set guards against cyclic \$ref chains: schemas whose URL is
    already in $seen are skipped.
  */
  collect-property-names-recursive_ type/SchemaType --result/Set --seen/Set -> none:
    if seen.contains type.url: return
    seen.add type.url
    if type.properties and type.properties.properties:
      type.properties.properties.do: | name/string _ |
        result.add name
    if not type.all-of: return
    type.all-of.subschemas.do: | sub/Schema |
      sub-type := schema-type sub
      if sub-type.ref:
        collect-property-names-recursive_ (schema-type sub-type.resolved.schema)
            --result=result
            --seen=seen
      else if sub-type.properties:
        collect-property-names-recursive_ sub-type --result=result --seen=seen

  /** The names of all required properties, including the ones from `allOf`. */
  required-set_ type/SchemaType --seen/Set={} -> Set:
    result := {}
    if seen.contains type.url: return result
    seen.add type.url
    if type.required: result.add-all type.required.properties
    if type.ref: result.add-all (required-set_ (schema-type type.ref.target) --seen=seen)
    if type.all-of:
      type.all-of.subschemas.do: | sub/Schema |
        result.add-all (required-set_ (schema-type sub) --seen=seen)
    return result

  static is-subset_ a/Set b/Set -> bool:
    a.do: if not b.contains it: return false
    return true

  library-gen-for-url_ uri/UriReference -> LibraryGen:
    library/toit-gen.Library := library-for-uri_.call uri
    library-of-class_[uri] = library
    return library-gens_.get library --init=:
      LibraryGen library --run=this

/**
A schema property declared as a field on a generated class.

Bundles the JSON property name, the property's schema type, and the
  generated field definition.
*/
class PropertyField_:
  name/string
  type/SchemaType
  field/toit-gen.VarDefinition
  presence-field/toit-gen.VarDefinition?
  is-required/bool

  constructor .name .type .field --.presence-field=null --.is-required:

/**
A oneOf variant prepared for heuristic (discriminator-less) dispatch.
*/
class OneOfVariant_:
  url/UriReference
  // The property names the variant requires.
  required/Set
  // All property names the variant declares (required and optional).
  declared/Set

  constructor .url --.required --.declared:

class LibraryGen:
  library/toit-gen.Library
  run_/Generator_
  core-import/toit-gen.Import
  // Imports from this library to other libraries within the same program,
  // keyed by target Library identity.
  cross-library-imports_/Map ::= {:}  // From toit-gen.Library to toit-gen.Import.

  constructor .library --run/Generator_:
    run_ = run
    core-import = library.add-core-import

  class-manager -> ClassManager:
    return run_.class-manager

  /**
  Generates fields for $source-type's properties on $target.

  Skips property names already in $declared (e.g. inherited from a super-class
    chain or contributed by an earlier source on this class). Adds newly-declared
    names to $declared.

  Returns a $PropertyField_ for each newly-declared field, in property
    iteration order. Skipped properties simply do not appear in the result.
  */
  gen-fields_ source-type/SchemaType --target/toit-gen.Class --declared/Set -> List:
    result := []
    if not source-type.properties or not source-type.properties.properties: return result
    source-type.properties.properties.do: | prop-name/string schema/Schema |
      if declared.contains prop-name: continue.do
      prop-type := run_.schema-type schema
      field-qualified-type := run_.gen-type prop-type
      field-type-import := gen-import_ field-qualified-type
      field-type-ref/toit-gen.Ref := ?
      if field-type-import:
        field-type-ref = toit-gen.ImportedRef field-type-import field-qualified-type.clazz
      else:
        field-type-ref = toit-gen.Ref field-qualified-type.clazz

      is-required := source-type.required != null
          and source-type.required.properties.contains prop-name
      field := toit-gen.VarDefinition.field prop-name
          --type=field-type-ref
          --is-nullable=(not is-required or prop-type.is-type-nullable)
          --initial=null
          --is-final=true
      if prop-type.description-annotation:
        field.toitdoc = [prop-type.description-annotation.value]
      target.fields.add field
      presence-field/toit-gen.VarDefinition? := null
      // Optional nullable properties need a separate presence bit to
      // distinguish absence from an explicit null. For optional non-nullable
      // properties the nullable storage field already encodes absence.
      if not is-required and prop-type.is-type-nullable:
        presence-field = toit-gen.VarDefinition.field "has-$prop-name"
            --type=(toit-gen.ImportedRef core-import class-manager.bool-class)
            --initial=null
            --is-final=true
        target.fields.add presence-field
      result.add (PropertyField_ prop-name prop-type field
          --presence-field=presence-field
          --is-required=is-required)
      declared.add prop-name
    return result

  /**
  Generates constructor body statements that initialize the fields of
    $property-fields from a `data/Map` parameter.

  For required fields uses `data[key]` (throws on missing). For nullable
    fields uses `data.get key` so a missing key resolves to null rather
    than throwing.
  */
  gen-constructor-body_ property-fields/List --data-arg/toit-gen.VarDefinition --body/toit-gen.Sequence -> none:
    property-fields.do: | prop/PropertyField_ |
      lookup/toit-gen.Expression := prop.field.is-nullable
          ? toit-gen.Call (toit-gen.Ref data-arg) "get" --arguments=[toit-gen.Literal prop.name]
          : toit-gen.Index (toit-gen.Ref data-arg) (toit-gen.Literal prop.name)
      converted := prop.type.convert-from-json lookup
          --class-manager=class-manager
          --nullable=prop.field.is-nullable
          --gen-ref=: | t/SchemaType |
            qualified := run_.gen-type t
            imp := gen-import_ qualified
            if imp:
              toit-gen.ImportedRef imp qualified.clazz
            else:
              toit-gen.Ref qualified.clazz
      body.assign (toit-gen.Ref prop.field) converted
      if prop.presence-field:
        present := toit-gen.Call (toit-gen.Ref data-arg) "contains"
            --arguments=[toit-gen.Literal prop.name]
        body.assign (toit-gen.Ref prop.presence-field) present

  /**
  Appends to-json map entries for required $property-fields.

  Optional properties are inserted conditionally after the map is created, so
    absent properties are never added to it.
  */
  gen-required-to-json-entries_ property-fields/List --keys/List --values/List -> none:
    property-fields.do: | prop/PropertyField_ |
      if not prop.is-required: continue.do
      field-ref := toit-gen.Ref prop.field
      converted := prop.type.convert-to-json field-ref --nullable=prop.field.is-nullable
      keys.add (toit-gen.Literal prop.name)
      values.add converted

  gen-class type/SchemaType -> none:
    // Check if this is a oneOf base schema.
    if run_.one-of-mapping_.contains type.url:
      gen-one-of-base_ type
      return

    // The public face: an interface for schemas referenced as allOf parents,
    // a regular class otherwise. The impl class is the same when the public
    // face is a class; for interfaces, it's the private impl class.
    public-clazz := class-manager[type.url]
    impl-clazz := class-manager.target-class type.url
    is-interface := public-clazz != impl-clazz

    if type.description-annotation:
      public-clazz.toitdoc = [type.description-annotation.value]

    // Collect direct allOf $ref parents in declaration order. The first one
    // becomes the `extends` parent for the public interface (its members
    // propagate without redeclaration); the rest go in `implements` (those
    // members must be redeclared in the interface body).
    direct-parent-interfaces := []
    first-parent-type/SchemaType? := null
    if type.all-of:
      type.all-of.subschemas.do: | sub/Schema |
        sub-type := run_.schema-type sub
        if not sub-type.ref: continue.do
        ref-target-type := run_.schema-type sub-type.resolved.schema
        run_.gen-type ref-target-type
        parent-itf := class-manager[ref-target-type.url]
        if parent-itf and parent-itf.kind == toit-gen.Class.INTERFACE:
          direct-parent-interfaces.add parent-itf
          if not first-parent-type: first-parent-type = ref-target-type

    run_.one-of-parents_.get type.url --if-present=: | parent-urls/Set |
      parent-urls.do: | parent-url/UriReference |
        parent-itf := class-manager[parent-url]
        if not direct-parent-interfaces.contains parent-itf:
          public-clazz.interfaces.add (toit-gen.Ref parent-itf)

    if is-interface:
      // First parent → extends (single-inheritance, members propagate).
      // Remaining parents → implements (require redeclaration).
      if not direct-parent-interfaces.is-empty:
        public-clazz.super-class = toit-gen.Ref direct-parent-interfaces.first
        for i := 1; i < direct-parent-interfaces.size; i++:
          public-clazz.interfaces.add (toit-gen.Ref direct-parent-interfaces[i])
      impl-clazz.interfaces.add (toit-gen.Ref public-clazz)
    else:
      // Leaf class: list direct parent interfaces. Transitive compatibility
      // comes from the parent interfaces' own extends/implements chain.
      direct-parent-interfaces.do: | itf/toit-gen.Class |
        impl-clazz.interfaces.add (toit-gen.Ref itf)

    // Collect all property sources transitively. Order: own → allOf $ref
    // parents (recursive) → inline allOf subschemas (recursive). Dedup by
    // property name (first wins).
    declared/Set := {}
    property-fields := []
    collect-fields-recursive_ type
        --target=impl-clazz
        --declared=declared
        --property-fields=property-fields
        --seen={}

    // Generate the public immutable-model constructor. All properties are
    // named so schema declaration order cannot make a required positional
    // parameter follow an optional one.
    if not is-interface:
      model-parameters := []
      property-fields.do: | prop/PropertyField_ |
        field-parameter := toit-gen.VarDefinition.field-parameter prop.field
            --is-named=true
            --initial=(prop.is-required ? null : toit-gen.Literal null)
        model-parameters.add field-parameter
        if prop.presence-field:
          model-parameters.add (toit-gen.VarDefinition.field-parameter prop.presence-field
              --is-named=true
              --initial=null)
      model-constructor := toit-gen.Function.constr
          --parameters=model-parameters
          toit-gen.Sequence
      impl-clazz.members.add model-constructor

    // Generate from-json constructor on the impl class.
    data-arg := toit-gen.VarDefinition.parameter "data"
        --type=toit-gen.ImportedRef core-import class-manager.map-class
    constructor-body := toit-gen.Sequence
    gen-constructor-body_ property-fields --data-arg=data-arg --body=constructor-body
    constr := toit-gen.Function.constr --name="from-json" --parameters=[data-arg] constructor-body
    impl-clazz.members.add constr

    // Generate to-json on the impl class.
    to-json-body := toit-gen.Sequence
    map-keys := []
    map-values := []
    gen-required-to-json-entries_ property-fields --keys=map-keys --values=map-values
    map-literal := toit-gen.MapLiteral map-keys map-values
    result-map := to-json-body.define "result" map-literal
    property-fields.do: | prop/PropertyField_ |
      if prop.is-required: continue.do
      field-ref := toit-gen.Ref prop.field
      converted := prop.type.convert-to-json field-ref --nullable=prop.field.is-nullable
      add-body := toit-gen.Sequence
      add-body.add (toit-gen.Statement (toit-gen.IndexAssign
          (toit-gen.Ref result-map)
          (toit-gen.Literal prop.name)
          converted))
      present/toit-gen.Expression := prop.presence-field
          ? toit-gen.Ref prop.presence-field
          : toit-gen.Binary field-ref "!=" (toit-gen.Literal null)
      to-json-body.iff present add-body
    to-json-body.ret (toit-gen.Ref result-map)
    to-json-map-ref := toit-gen.ImportedRef core-import class-manager.map-class
    to-json-method := toit-gen.Function "to-json"
        --parameters=[]
        --return-type=to-json-map-ref
        to-json-body
    // Properties can't have this name.
    to-json-method.name = to-json-method.preferred-name
    impl-clazz.members.add to-json-method

    if is-interface:
      // Members inherited from the extends parent's chain don't need to be
      // redeclared on this interface; only members from `implements` parents
      // and own/inline must be declared.
      inherited-via-extends/Set := {}
      if first-parent-type:
        run_.collect-property-names-recursive_ first-parent-type
            --result=inherited-via-extends
            --seen={}
      gen-interface-members_ public-clazz
          --property-fields=property-fields
          --impl=impl-clazz
          --skip=inherited-via-extends
      library.classes.add public-clazz
    library.classes.add impl-clazz

  /**
  Walks $type's allOf chain transitively, generating fields on $target for
    every property encountered (deduped by name). $declared is updated with
    the names of newly-declared fields, and $property-fields receives the
    generated $PropertyField_ entries in declaration order.

  Order: $type's own properties first, then each allOf \$ref parent (recursing
    into the parent's own allOf chain), then each inline allOf subschema
    (also recursing).

  The $seen set guards against cyclic \$ref chains: schemas whose URL is
    already in $seen are skipped.
  */
  collect-fields-recursive_ type/SchemaType
      --target/toit-gen.Class
      --declared/Set
      --property-fields/List
      --seen/Set
      -> none:
    if seen.contains type.url: return
    seen.add type.url
    property-fields.add-all (gen-fields_ type --target=target --declared=declared)
    if not type.all-of: return
    type.all-of.subschemas.do: | sub/Schema |
      sub-type := run_.schema-type sub
      if sub-type.ref:
        ref-target-type := run_.schema-type sub-type.resolved.schema
        collect-fields-recursive_ ref-target-type
            --target=target
            --declared=declared
            --property-fields=property-fields
            --seen=seen
      else if sub-type.properties and sub-type.properties.properties:
        collect-fields-recursive_ sub-type
            --target=target
            --declared=declared
            --property-fields=property-fields
            --seen=seen

  /**
  Populates an interface declaration with abstract getter signatures (one per
    property in $property-fields whose name is not in $skip) and a factory
    `constructor.from-json` that returns a fresh $impl instance.

  $skip holds names inherited via the interface's `extends` parent — those
    don't need to be redeclared.

  Toit interfaces accept method signatures (no body, no `abstract` keyword)
    plus factory constructors with bodies; the patched toit-gen renders these
    correctly when the enclosing class has `kind == INTERFACE`.
  */
  gen-interface-members_ itf/toit-gen.Class --property-fields/List --impl/toit-gen.Class --skip/Set -> none:
    property-fields.do: | prop/PropertyField_ |
      if skip.contains prop.name: continue.do
      // Reuse the impl field's type ref for the getter return type. Sharing
      // a Ref node between tree positions is sanctioned by toit-gen.
      getter := toit-gen.Function prop.name
          --parameters=[]
          --return-type=prop.field.type
          --is-abstract
          null
      itf.members.add getter
      if prop.presence-field:
        presence-getter := toit-gen.Function prop.presence-field.preferred-name
            --parameters=[]
            --return-type=prop.presence-field.type
            --is-abstract
            null
        itf.members.add presence-getter
    itf.members.add gen-abstract-to-json_
    // Factory: constructor.from-json data/Map -> Itf  (return Impl_.from-json data)
    data-arg := toit-gen.VarDefinition.parameter "data"
        --type=toit-gen.ImportedRef core-import class-manager.map-class
    factory-body := toit-gen.Sequence
    factory-body.ret
        toit-gen.Call (toit-gen.Ref impl) "from-json" --arguments=[toit-gen.Ref data-arg]
    factory := toit-gen.Function.constr --name="from-json" --parameters=[data-arg] factory-body
    itf.members.add factory

  gen-abstract-to-json_ -> toit-gen.Function:
    result := toit-gen.Function "to-json"
        --parameters=[]
        --return-type=(toit-gen.ImportedRef core-import class-manager.map-class)
        --is-abstract
    result.name = result.preferred-name
    return result

  /**
  Generates an interface for a oneOf schema.

  It is an interface, since a variant can be part of several oneOf schemas.

  Creates a factory `constructor.from-json` that dispatches to the
    appropriate variant based on the discriminator property value.
  */
  gen-one-of-base_ type/SchemaType -> none:
    qualified-clazz := type.type class-manager
    clazz := qualified-clazz.clazz
    if type.description-annotation:
      clazz.toitdoc = [type.description-annotation.value]

    // A oneOf schema can be a variant of another one.
    run_.one-of-parents_.get type.url --if-present=: | parent-urls/Set |
      parent-urls.do: | parent-url/UriReference |
        if parent-url != type.url:
          clazz.interfaces.add (toit-gen.Ref class-manager[parent-url])

    clazz.members.add gen-abstract-to-json_

    // Factory constructor.from-json that dispatches to variants.
    disc-prop := run_.one-of-discriminator_.get type.url
    mapping := run_.one-of-mapping_[type.url]
    data-arg := toit-gen.VarDefinition.parameter "data"
        --type=toit-gen.ImportedRef core-import class-manager.map-class
    factory-body := toit-gen.Sequence

    if disc-prop:
      // Discriminator-based dispatch.
      disc-var := factory-body.define "type"
          toit-gen.Index (toit-gen.Ref data-arg) (toit-gen.Literal disc-prop)
      mapping.do: | disc-value/string variant-url/UriReference |
        variant-class := class-manager[variant-url]
        if variant-class:
          condition := toit-gen.Binary
              (toit-gen.Ref disc-var)
              "=="
              (toit-gen.Literal disc-value)
          then-body := toit-gen.Sequence
          then-body.ret
              toit-gen.Call (toit-gen.Ref variant-class) "from-json" --arguments=[toit-gen.Ref data-arg]
          factory-body.iff condition then-body
      factory-body.add
          toit-gen.Throw
              toit-gen.StringInterpolation ["Unknown $disc-prop: ", toit-gen.Ref disc-var, ""]
    else:
      // Heuristic dispatch without a discriminator: a variant matches when
      // the input contains all of the variant's required properties. The
      // variants are tested in the order computed by
      // $order-variants-for-dispatch_, which guarantees that a check can
      // only fire for inputs of its own variant. We fail at codegen when no
      // such order exists rather than emit dispatch that's wrong on edge
      // cases at runtime.
      ordered := order-variants-for-dispatch_ type mapping
      ordered.do: | variant/OneOfVariant_ |
        from-json-call := toit-gen.Call (toit-gen.Ref class-manager[variant.url]) "from-json"
            --arguments=[toit-gen.Ref data-arg]
        condition/toit-gen.Expression? := null
        variant.required.do: | prop-name/string |
          check := toit-gen.Call (toit-gen.Ref data-arg) "contains"
              --arguments=[toit-gen.Literal prop-name]
          condition = condition ? (toit-gen.Binary condition "and" check) : check
        if condition:
          then-body := toit-gen.Sequence
          then-body.ret from-json-call
          factory-body.iff condition then-body
        else:
          // A variant without required properties is always ordered last and
          // acts as the catch-all.
          factory-body.ret from-json-call
      if ordered.is-empty or not ordered.last.required.is-empty:
        factory-body.add
            toit-gen.Throw (toit-gen.Literal "No matching variant")
    factory := toit-gen.Function.constr --name="from-json" --parameters=[data-arg] factory-body
    clazz.members.add factory

    library.classes.add clazz

  /**
  Finds the SchemaType for a variant URL.
  */
  find-variant-type_ variant-url/UriReference -> SchemaType?:
    schema := run_.schema-by-url_.get variant-url
    if not schema: return null
    return run_.schema-type schema

  /**
  Finds the dispatch order for the variants of the discriminator-less $base-type.

  Throws if the variants aren't statically distinguishable. This is
    user-fixable: add a discriminator on $base-type.
  */
  order-variants-for-dispatch_ base-type/SchemaType mapping/Map -> List:
    variant-types := []
    mapping.do: | _/string variant-url/UriReference |
      variant-type := find-variant-type_ variant-url
      if variant-type and class-manager[variant-url]: variant-types.add variant-type
    return run_.order-variants_ variant-types --if-undecidable=: | remaining/List |
      urls := remaining.map: | variant/OneOfVariant_ | variant.url.to-string
      throw "Discriminator-less oneOf at $(base-type.url) cannot statically distinguish variants $(urls.join ", "). Add a discriminator."

  gen-import_ qualified/QualifiedType_ -> toit-gen.Import?:
    uri := qualified.uri
    if not uri:
      // `any` is a builtin keyword; it can't be imported from core.
      if qualified.clazz == class-manager.any-class: return null
      return core-import
    target-library/toit-gen.Library? := run_.library-of-class_.get uri
    if not target-library or target-library == library: return null
    return cross-library-imports_.get target-library --init=:
      // Build path segments for the target library. Toit imports use dotted
      // module paths; we strip a leading "src/" and any ".toit" suffix.
      path := target-library.path
      if path.starts-with "src/": path = path[4..]
      if path.ends-with ".toit": path = path[..path.size - 5]
      segments := path.split "/"
      imp := toit-gen.Import segments
      library.imports.add imp
      imp
