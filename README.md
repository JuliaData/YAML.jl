# YAML

[![CI](https://github.com/JuliaData/YAML.jl/workflows/CI/badge.svg)](https://github.com/JuliaData/YAML.jl/actions?query=workflow%3ACI)
[![codecov](https://codecov.io/gh/JuliaData/YAML.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaData/YAML.jl)

[YAML](http://yaml.org/) is a flexible data serialization format that is
designed to be easily read and written by human beings.

This library parses YAML documents into native Julia types and dumps them back into YAML documents.

## Synopsis

For most purposes there is one important function: `YAML.load`, which takes a
string and parses it the first YAML document it finds.

To parse a file use `YAML.load_file`, and to parse every document in a file
use `YAML.load_all` or `YAML.load_all_file`.

Given a YAML document like the following

```yaml
receipt:     Oz-Ware Purchase Invoice
date:        2012-08-06
customer:
    given:   Dorothy
    family:  Gale

items:
    - part_no:   A4786
      descrip:   Water Bucket (Filled)
      price:     1.47
      quantity:  4

    - part_no:   E1628
      descrip:   High Heeled "Ruby" Slippers
      size:      8
      price:     100.27
      quantity:  1

bill-to:  &id001
    street: |
            123 Tornado Alley
            Suite 16
    city:   East Centerville
    state:  KS

ship-to:  *id001

specialDelivery:  >
    Follow the Yellow Brick
    Road to the Emerald City.
    Pay no attention to the
    man behind the curtain.
```

It can be loaded with

```julia
import YAML
data = YAML.load_file("test.yml")
println(data)
```

Which will show you something like this.

```
{"date"=>Aug 6, 2012 12:00:00 AM PDT,"ship-to"=>{"street"=>"123 Tornado Alley\nSuite 16\n","state"=>"KS","city"=>"East Centerville"},"customer"=>{"given"=>"Dorothy","family"=>"Gale"},"specialDelivery"=>"Follow the Yellow Brick\nRoad to the Emerald City.\nPay no attention to the\nman behind the curtain.\n","items"=>{{"price"=>1.47,"descrip"=>"Water Bucket (Filled)","part_no"=>"A4786","quantity"=>4}  …  {"price"=>100.27,"size"=>8,"descrip"=>"High Heeled \"Ruby\" Slippers","part_no"=>"E1628","quantity"=>1}},"bill-to"=>{"street"=>"123 Tornado Alley\nSuite 16\n","state"=>"KS","city"=>"East Centerville"},"receipt"=>"Oz-Ware Purchase Invoice"}
```

Note that ints and floats are recognized, as well as timestamps which are parsed
into `Date` or `DateTime` values. Text shaped like a timestamp that names an
impossible date or time, such as `2001-13-01`, loads as a string. Also, anchors
and references work as expected, without making a copy.

Dictionaries are parsed into instances of `Dict{Any,Any}` by default.
You can, however, specify a custom type in which to parse all dictionaries.

```julia
# using Symbol keys
data = YAML.load_file("test.yml"; dicttype=Dict{Symbol,Any})

# maintaining the order from the YAML file
using OrderedCollections
data = YAML.load_file("test.yml"; dicttype=OrderedDict{String,Any})

# specifying a default value
using DataStructures
data = YAML.load_file("test.yml"; dicttype=()->DefaultDict{String,Any}(Missing))
```

To read application-specific tags, pass a `Dict` that maps each tag to a function.
The function receives the constructor and the node, and returns the Julia value.
`YAML.construct_scalar`, `YAML.construct_sequence`, and `YAML.construct_mapping`
read the contents of a node.

```julia
@enum AgeGroup child adult senior
constructors = Dict("!agegroup" => (constructor, node) ->
    AgeGroup(parse(Int, YAML.construct_scalar(constructor, node))))
YAML.load("- !agegroup 1\n- !agegroup 2", constructors) # [adult, senior]
```

To read every tag that starts with a prefix, pass a second `Dict`. Its functions
also receive the rest of the tag.

```julia
units = Dict("!unit/" => (constructor, suffix, node) ->
    (suffix, YAML.construct_scalar(constructor, node)))
YAML.load("speed: !unit/kmh 80", nothing, units) # Dict("speed" => ("kmh", "80"))
```

### Compiling with JuliaC

`YAML.load` and its variants can be compiled by
[JuliaC](https://github.com/JuliaLang/JuliaC.jl) with `--trim=safe` when they are given
a `YAML.StaticConstructor`:

```julia
data = YAML.load_file("test.yml", YAML.StaticConstructor())
data isa Dict{String,Any} || error("expected a mapping")
```

Mappings load as `Dict{String,Any}`, or as the type passed to `StaticConstructor`. The
default `Dict{Any,Any}` cannot be used, because hashing a key of unknown type needs dynamic
dispatch. Custom tags, `!!binary`, and input that is not UTF-8 are not supported; see the
docstring of `YAML.StaticConstructor` for the details. Values have type `Any`, so check them
with `isa` before use. Writing compiles when the types of all the elements are concrete, as
in a `Dict{String,Vector{Float64}}`, but not for a `Dict{String,Any}`. It needs Julia 1.13,
while loading also compiles on Julia 1.12.

If the build fails in `Libiconv_jll`, pin it to v1.18.0 in the environment of your program.

## Writing to YAML

Similar to reading files, you can emit Julia objects to YAML files by calling
`write_file`, or to a string object by calling `write`. Tuples and sets are
written as sequences, named tuples as mappings, `missing` as null like
`nothing`, and rationals and irrationals such as `π` as the nearest float,
because YAML has no type for them. A complex number is written as a mapping
with keys `re` and `im`. Dictionary keys that are not text are written as their
values would be, and a nonempty collection key as an explicit `?` key, so a
`Dict((1, 2) => 3)` loads back as `Dict([1, 2] => 3)`.

For example, you can reproduce the above file from the variable `data`

```julia
import YAML
YAML.write_file("test-output.yml", data)
```

which gives you (omitting the precise format but maintaining the content)

```yaml
receipt: "Oz-Ware Purchase Invoice"
items:
  - part_no: "A4786"
    price: 1.47
    descrip: "Water Bucket (Filled)"
    quantity: 4
  - part_no: "E1628"
    price: 100.27
    size: 8
    descrip: "High Heeled "Ruby" Slippers"
    quantity: 1
customer:
  given: "Dorothy"
  family: "Gale"
ship-to:
  city: "East Centerville"
  street: |
      123 Tornado Alley
      Suite 16

  state: "KS"
bill-to:
  city: "East Centerville"
  street: |
      123 Tornado Alley
      Suite 16

  state: "KS"
specialDelivery: |
    Follow the Yellow Brick Road to the Emerald City. Pay no attention to the man behind the curtain.

date: 2012-08-06
```

## Not yet implemented

  * When writing YAML files, you cannot use additional constructors like you can when reading.
  * Parsing sexigesimal numbers.
  * Fractions of seconds in timestamps.
  * Specific time-zone offsets in timestamps.
