#!/usr/bin/env julia

module YAMLTests

import YAML
import Base.Filesystem
using StringEncodings: encode, decode, @enc_str
using Dates: Date, DateTime
using Test

const tests = [
    "spec-02-01",
    "spec-02-02",
    "spec-02-03",
    "spec-02-04",
    "spec-02-05",
    "spec-02-06",
    "spec-02-07",
    "spec-02-08",
    "spec-02-09",
    "spec-02-10",
    "spec-02-11",
    "spec-02-12",
    "spec-02-13",
    "spec-02-14",
    "spec-02-15",
    "spec-02-16",
    "spec-02-17",
    "spec-02-18",
    "spec-02-19",
    "spec-02-20",
    "spec-02-21",
    "spec-02-22",
    "spec-02-23",
    "empty_scalar",
    "no_trailing_newline",
    "windows_newlines",
    "escape_sequences",
    "issue15",
    "issue30",
    "issue36",
    "issue39",
    "issue132",
    "cartesian",
    "ar1",
    "ar1_cartesian",
    "merge-01",
    "version-colon",
    "multi-constructor",
    "utf-8-bom",
    "utf-32-be",
    "empty_tag",
    "empty_list_elem",
    "empty_key",
    "nested_empty_array",
    "keys_need_quoting",
]

# ignore some test cases in write_and_load testing
const test_write_ignored = [
    "spec-02-17",
    "escape_sequences",
    "cartesian",
    "ar1",
    "ar1_cartesian",
    "multi-constructor"
]

# test custom tags
function construct_type_map(t::Symbol, constructor::YAML.Constructor,
                            node::YAML.Node)
    mapping = YAML.construct_mapping(constructor, node)
    mapping[:tag] = t
    mapping
end

function TestConstructor()
    pairs = [("!Cartesian", :Cartesian),
             ("!AR1", :AR1)]
    ret = YAML.SafeConstructor()
    for (t,s) in pairs
        YAML.add_constructor!(ret, t) do c, n
            construct_type_map(s, c, n)
        end
    end

    YAML.add_multi_constructor!(ret, "!addtag:") do constructor::YAML.Constructor, tag, node
        construct_type_map(Symbol(tag), constructor, node)
    end

    ret
end

const more_constructors = let
    pairs = [("!Cartesian", :Cartesian),
             ("!AR1", :AR1)]
    Dict{String,Function}([(t, (c, n) -> construct_type_map(s, c, n))
                           for (t, s) in pairs])
end

const multi_constructors = Dict{String, Function}(
    "!addtag:" => (c, t, n) -> construct_type_map(Symbol(t), c, n)
)

# write a file, then load its contents to be tested again
function write_and_load(data::Any)
    path = Filesystem.tempname() * ".yml" # path to a temporary file
    try
        YAML.write_file(path, data)
        return YAML.load_file(path, more_constructors)
    finally
        Filesystem.rm(path, force=true)
    end
end

# Reverse end of line conventions to get testing of both LF and CRLF
# line endings regardless of platform. If there are already mixed line
# endings, it is not so important what this transformation does.
function reverse_eol(s)
    encoding = YAML.detect_encoding(IOBuffer(s))
    s = decode(s, encoding)
    if occursin("\r\n", s)
        s = replace(s, "\r\n" => "\n")
    else
        s = replace(s, "\n" => "\r\n")
    end
    encode(s, encoding)
end

const testdir = dirname(@__FILE__)
mktempdir() do tmpdir
    tmp_file_name = joinpath(tmpdir, "reversed_eol.yaml")
    @testset for test in tests, eol in (:native, :foreign)
        yaml_file_name = joinpath(testdir, "yaml/$test.yaml")
        julia_file_name = joinpath(testdir, "julia/$test.jl")

        if eol == :foreign
            write(tmp_file_name, reverse_eol(read(yaml_file_name)))
            yaml_file_name = tmp_file_name
        end

        yaml_string = read(yaml_file_name, String)
        expected = evalfile(julia_file_name)

        @testset "Load from File" begin
            @test begin
                data = YAML.load_file(
                    yaml_file_name,
                    TestConstructor()
                )
                isequal(data, expected)
            end
            @test begin
                dictData = YAML.load_file(
                    yaml_file_name,
                    more_constructors, multi_constructors
                )
                isequal(dictData, expected)
            end
        end

        @testset "Load from String" begin
            @test begin
                data = YAML.load(
                    yaml_string,
                    TestConstructor()
                )
                isequal(data, expected)
            end

            @test begin
                dictData = YAML.load(
                    yaml_string,
                    more_constructors, multi_constructors
                )
                isequal(dictData, expected)
            end
        end

        @testset "Load All from File" begin
            @test begin
                data = YAML.load_all_file(
                    yaml_file_name,
                    TestConstructor()
                )
                isequal(first(data), expected)
            end

            @test begin
                dictData = YAML.load_all_file(
                    yaml_file_name,
                    more_constructors, multi_constructors
                )
                isequal(first(dictData), expected)
            end
        end

        @testset "Load All from String" begin
            @test begin
                data = YAML.load_all(
                    yaml_string,
                    TestConstructor()
                )
                isequal(first(data), expected)
            end

            @test begin
                dictData = YAML.load_all(
                    yaml_string,
                    more_constructors, multi_constructors
                )
                isequal(first(dictData), expected)
            end
        end

        if !in(test, test_write_ignored)
            @testset "Writing" begin
                @test begin
                    data = YAML.load_file(
                        yaml_file_name,
                        more_constructors
                    )
                    isequal(write_and_load(data), expected)
                end
            end
        else
            println("WARNING: I do not test the writing of $test")
        end
    end
end

const encodings = [
    enc"UTF-8", enc"UTF-16BE", enc"UTF-16LE", enc"UTF-32BE", enc"UTF-32LE"
]
@testset for encoding in encodings
    data = encode("test", encoding)
    @test YAML.detect_encoding(IOBuffer(data)) == encoding
    @test YAML.load(IOBuffer(data)) == "test"

    #with explicit BOM
    data = encode("\uFEFFtest", encoding)
    @test YAML.detect_encoding(IOBuffer(data)) == encoding
    @test YAML.load(IOBuffer(data)) == "test"
end

@testset "bytes that are not valid in the detected encoding" begin
    # an unpaired UTF-16 surrogate, a UTF-32 code point beyond U+10FFFF, and a UTF-16 high
    # surrogate followed by a character instead of a low surrogate
    for bytes in (UInt8[0x2d, 0x00, 0x00, 0xdf, 0x00], UInt8[0x00, 0x00, 0x00, 0x78, 0x00, 0x11, 0x00, 0x00],
                  UInt8[0xff, 0xfe, 0x78, 0x00, 0x00, 0xd8, 0x79, 0x00])
        @test_throws YAML.ScannerError YAML.load(IOBuffer(bytes))
    end
end

const multidoc_contents = """
\ufeff---\r
test: 1
\ufeff---
test: 2

\ufeff---
test: 3
\ufeff---
42
"""

@testset "multi_doc_bom" begin
    iterable = YAML.load_all(multidoc_contents)
    (val, state) = iterate(iterable)
    @test isequal(val, Dict("test" => 1))
    (val, state) = iterate(iterable, state)
    @test isequal(val, Dict("test" => 2))
    (val, state) = iterate(iterable, state)
    @test isequal(val, Dict("test" => 3))
    (val, state) = iterate(iterable, state)
    @test isequal(val, 42)
    @test iterate(iterable, state) === nothing
end

@testset "multi_doc_file" begin
    fname = tempname()
    open(fname, "w") do f
        write(f, multidoc_contents)
    end
    iterable = YAML.load_all_file(fname)
    (val, state) = iterate(iterable)
    @test isequal(val, Dict("test" => 1))
    (val, state) = iterate(iterable, state)
    @test isequal(val, Dict("test" => 2))
    (val, state) = iterate(iterable, state)
    @test isequal(val, Dict("test" => 3))
    (val, state) = iterate(iterable, state)
    @test isequal(val, 42)
    @test iterate(iterable, state) === nothing
    rm(fname)
end

@testset "multi_doc_iteration_protocol" begin
    fname = tempname()
    open(fname, "w") do f
        write(f, multidoc_contents)
    end
    iterable = YAML.load_all_file(fname)
    @test Base.IteratorSize(YAML.YAMLDocIterator) == Base.SizeUnknown()
    @test Base.IteratorEltype(YAML.YAMLDocIterator) == Base.EltypeUnknown()
    @test length(collect(iterable)) == 4
    rm(fname)
end

# test that an OrderedDict is written in the correct order
using OrderedCollections, DataStructures
@test strip(YAML.yaml(OrderedDict(:c => 3, :b => 2, :a => 1))) == join(["c: 3", "b: 2", "a: 1"], "\n")

# test that arbitrary dicttypes can be parsed
const dicttypes = [
    Dict{Any,Any},
    Dict{String,Any},
    Dict{Symbol,Any},
    OrderedDict{String,Any},
    () -> DefaultDict{String,Any}(Missing),
]
@testset for dicttype in dicttypes
    data = YAML.load_file(
        joinpath(testdir, "nested-dicts.data"),
        more_constructors;
        dicttype=dicttype
    )
    if typeof(dicttype) <: Function
        dicttype = typeof(dicttype())
    end # check the return type of function dicttypes
    _key(k::String) = keytype(dicttype) == Symbol ? Symbol(k) : k # String or Symbol key
    @test typeof(data) == dicttype
    @test typeof(data[_key("outer")]) == dicttype
    @test typeof(data[_key("outer")][_key("inner")]) == dicttype
    @test data[_key("outer")][_key("inner")][_key("something_unrelated")] == "1" # for completeness

    # type-specific tests
    if dicttype <: OrderedDict
        @test [k for (k,v) in data] == [_key("outer"), _key("anything_later")] # correct order
    elseif [k for (k,v) in data] == [_key("outer"), _key("anything_later")]
        @warn "Test of OrderedDict might not be discriminative: the order is also correct in $dicttype"
    end
    if dicttype <: DefaultDict
        @test data[""] === missing
    end
end

const test_errors = [
    "invalid-tag"
]

@testset "YAML Errors" "error test = $test" for test in test_errors
    @test_throws YAML.ConstructorError YAML.load_file(
        joinpath(testdir, string(test, ".data")),
        TestConstructor()
    )
end

@testset "Custom Constructor" begin

    function MySafeConstructor()
        yaml_constructors = copy(YAML.default_yaml_constructors)
        delete!(yaml_constructors, nothing)
        YAML.Constructor(yaml_constructors)
    end


    function MyReallySafeConstructor()
        yaml_constructors = copy(YAML.default_yaml_constructors)
        delete!(yaml_constructors, nothing)
        ret = YAML.Constructor(yaml_constructors)
        YAML.add_multi_constructor!(ret, nothing) do constructor::YAML.Constructor, tag, node
            throw(YAML.ConstructorError(nothing, nothing,
                "could not determine a constructor for the tag '$(tag)'",
                node.start_mark))
        end
        ret
    end

    yamlString = """
    Test: !test
        test1: !test data
        test2: !test2
            - test1
            - test2
    """

    expected = Dict{Any,Any}("Test" => Dict{Any,Any}("test2"=>["test1", "test2"],"test1"=>"data"))

    @test isequal(YAML.load(yamlString, MySafeConstructor()), expected)
    @test_throws YAML.ConstructorError YAML.load(
        yamlString,
        MyReallySafeConstructor()
    )
end

@testset "constructor Dict with one function type" begin
    constructors = Dict("!tagged" => (c, n) -> "tagged " * YAML.construct_scalar(c, n))
    @test YAML.load("!tagged x", constructors) == "tagged x"
    @test collect(YAML.load_all("!tagged x", constructors)) == ["tagged x"]
end

@testset "percent-encoded UTF-8 in tags" begin
    constructors = Dict("tag:example.com,2000:app/é日本" => (c, n) -> "tagged " * YAML.construct_scalar(c, n))
    @test YAML.load("!<tag:example.com,2000:app/%C3%A9%E6%97%A5%E6%9C%AC> x", constructors) == "tagged x"
    @test YAML.load("%TAG !e! tag:example.com,2000:app/%C3%A9\n--- !e!%E6%97%A5%E6%9C%AC x", constructors) == "tagged x"
    @test_throws YAML.ScannerError YAML.load("!<tag:example.com,2000:app/%FF> x", constructors)
end

@testset "non-specific tag" begin
    # a lone "!" tag leaves the type to the resolver, as in PyYAML and Psych
    @test YAML.load("x: !") == Dict("x" => nothing)
    @test YAML.load("- !\n- ! a\n- ! 12") == [nothing, "a", 12]
    @test YAML.load("! [1, 2]") == [1, 2]
    @test YAML.load("! {a: 1}") == Dict("a" => 1)
end


# also check that things break correctly
@test_throws YAML.ConstructorError YAML.load_file(
    joinpath(testdir, "nested-dicts.data"),
    more_constructors;
    dicttype=Dict{Float64,Any}
)

@test_throws YAML.ConstructorError YAML.load_file(
    joinpath(testdir, "nested-dicts.data"),
    more_constructors;
    dicttype=Dict{Any,Float64}
)

@test_throws ArgumentError YAML.load_file(
    joinpath(testdir, "nested-dicts.data"),
    more_constructors;
    dicttype=(mistaken_argument) -> DefaultDict{String,Any}(mistaken_argument)
)

@test_throws ArgumentError YAML.load_file(
    joinpath(testdir, "nested-dicts.data"),
    more_constructors;
    dicttype=() -> 3.0 # wrong type
)

@test_throws YAML.ScannerError YAML.load("x: %")
if VERSION >= v"1.8"
    @test_throws "found character '%' that cannot start any token" YAML.load("x: %")
end

# issue 81
dict_content = ["key1" => [Dict("subkey1" => "subvalue1", "subkey2" => "subvalue2"), Dict()], "key2" => "value2"]
order_one = OrderedDict(dict_content...)
order_two = OrderedDict(dict_content[[2,1]]...) # reverse order
@test YAML.yaml(order_one) != YAML.yaml(order_two)
@test YAML.load(YAML.yaml(order_one)) == YAML.load(YAML.yaml(order_two))

# issue 89 - quotes in strings
@test YAML.load(YAML.yaml(Dict("a" => """a "quoted" string""")))["a"] == """a "quoted" string"""
@test YAML.load(YAML.yaml(Dict("a" => """a \\"quoted\\" string""")))["a"] == """a \\"quoted\\" string"""

# issue 108 - dollar signs in single-line strings
@test YAML.yaml("foo \$ bar") == "\"foo \$ bar\"\n"

@test YAML.load(YAML.yaml(Dict("a" => "")))["a"] == ""
@test YAML.load(YAML.yaml(Dict("a" => "nl at end\n")))["a"] == "nl at end\n"
@test YAML.load(YAML.yaml(Dict("a" => "one\nnl\n")))["a"] == "one\nnl\n"
@test YAML.load(YAML.yaml(Dict("a" => "many\nnls\n\n\n")))["a"] == "many\nnls\n\n\n"
@test YAML.load(YAML.yaml(Dict("a" => "no\ntrailing\nnls")))["a"] == "no\ntrailing\nnls"
@test YAML.load(YAML.yaml(Dict("a" => "foo\n\"bar\\'")))["a"] == "foo\n\"bar\\'"

@test YAML.load(YAML.yaml(Dict("a" => Dict()))) == Dict("a" => Dict())
@test YAML.load(YAML.yaml(Dict("a" => []))) == Dict("a" => [])

@testset "floats of every type load back as floats" begin
    for x in (NaN32, Inf32, -Inf32, Float16(NaN), Float16(Inf), -Float16(Inf), big(NaN), big(Inf), -big(Inf),
              1.5f0, 1f20, Float16(1e-5), 1e300, -1e300, 1e16, 1e-5, 5e-324, floatmax(Float64))
        y = YAML.load(YAML.yaml(Dict("k" => x)))["k"]
        @test y isa Float64 && isequal(oftype(x, y), x)
    end
    # YAML 1.1 readers such as PyYAML and Ruby's Psych read an unsigned exponent as a string
    @test YAML.yaml(1e300) == "1.0e+300\n"
    @test YAML.yaml(1f20) == "1.0e+20\n"
    @test YAML.yaml(1e-5) == "1.0e-5\n"
end

@testset "floats beyond the Float64 range" begin
    # YAML readers round a float that is too large or too small for Float64 to infinity or zero
    for (input, expected) in (("1e400", Inf), ("-1e400", -Inf), ("1e-400", 0.0), ("-1e-400", -0.0),
                              ("1.8e308", Inf), ("2e-324", 0.0), ("1_0.e400", Inf), ("!!float 1e999", Inf))
        @test isequal(YAML.load(input), expected)
        @test isequal(YAML.load("k: [$input]"), Dict("k" => [expected]))
    end
    @test YAML.load(YAML.yaml(big"1e400")) == Inf
end

@testset "explicit float tags reject non-decimal text" begin
    # only a decimal that rounds to zero or infinity takes the arbitrary-precision path
    for input in ("!!float 0b101", "!!float 0b1e400", "!!float 1@5", "!!float 1@400", "!!float 0x1p2000")
        @test_throws YAML.ConstructorError YAML.load(input)
    end
    @test YAML.load("!!float 1e400") == Inf
end

@testset "values that do not fit their explicit tag" begin
    bad = String([0xd8]) # not valid UTF-8
    for input in ("!!map x", "!!map [1]", "a: !!map b", "!!bool y", "!!bool " * bad, "!!int abc",
                  "!!int " * bad, "!!float abc", "!!float 1" * bad, "!!binary 0")
        @test_throws YAML.ConstructorError YAML.load(input)
    end
    @test_throws YAML.ConstructorError YAML.load("!!map x"; dicttype = Dict{String,Any})
end

# issue 114 - gracefully handle extra commas in flow collections
@testset "issue114" begin
    @test YAML.load("[3,4,]") == [3,4]
    @test YAML.load("{a:4,b:5,}") == Dict("a" => 4, "b" => 5)
    @test YAML.load("[?a:4, ?b:5]") == [Dict("a" => 4), Dict("b" => 5)]
    @test_throws YAML.ParserError YAML.load("[3,,4]")
    @test_throws YAML.ParserError YAML.load("{a: 3,,b:3}")
end

@testset "issue 125 (test_throw)" begin
    @test_throws YAML.ScannerError YAML.load(""" ''' """)
    @test_throws YAML.ScannerError YAML.load(""" ''''' """)
    @test_throws YAML.ParserError YAML.load(""" ''a'' """)
    @test_throws YAML.ScannerError YAML.load(""" '''a'' """)
end

# issue 129 - Comment only content
@testset "issue129" begin
    @test YAML.load("#") === nothing
    @test isempty(YAML.load_all("#"))
end

# issue 132 - load_all fails on windows
@testset "issue132" begin
    input = """
            ---
            creator: LAMMPS
            timestep: 0
            ...
            ---
            creator: LAMMPS
            timestep: 1
            ...
            """
    input_crlf = replace(input, "\n" => "\r\n")
    expected = [Dict("creator" => "LAMMPS", "timestep" => 0),
                Dict("creator" => "LAMMPS", "timestep" => 1)]
    @test collect(YAML.load_all(input)) == expected
    @test collect(YAML.load_all(input_crlf)) == expected
end

# issue #148 - warn unknown directives
@testset "issue #148" begin
    @test (@test_logs (:warn, """unknown directive name: "FOO" at line 1, column 4. We ignore this.""") YAML.load("""%FOO  bar baz\n\n--- "foo\"""")) == "foo"
    @test (@test_logs (:warn, """unknown directive name: "FOO" at line 1, column 4. We ignore this.""") (:warn, """unknown directive name: "BAR" at line 2, column 4. We ignore this.""") YAML.load("""%FOO\n%BAR\n--- foo""")) == "foo"
end

@testset "YAML directive version numbers" begin
    for version in ("99999999999999999999.1", "1.99999999999999999999", "1.1234567890")
        @test_throws YAML.ScannerError YAML.load("%YAML $version\n--- x")
    end
    @test YAML.load("%YAML 1.123456789\n--- x") == "x"
end

# issue #143 - load empty file
@testset "issue #143" begin
    @test YAML.load("") === nothing
    @test isempty(YAML.load_all(""))
end

# issue #144
@testset "issue #144" begin
    @test YAML.load("---") === nothing
end

# issue #226 - loadall stops on a null document
@testset "issue #226" begin
    @test collect(YAML.load_all("null")) == [nothing]
    input = """
            ---
            1
            ---
            null
            ---
            2
            """
    expected = [1, nothing, 2]
    @test collect(YAML.load_all(input)) == expected
end

# issue #236 - special string keys that require enclosure in quotes
@testset "issue #236" begin
    for char in "{}[]&*?#|-<>=!%@:`,\"'"
        test_case_1 = Dict(string(char) => 0.0)
        test_case_2 = Dict(string(char, "abcd") => 0.0)
        test_case_3 = Dict(string("abcd", char) => 0.0)
        test_case_4 = Dict(string("abcd", char, "efgh") => 0.0)

        @test YAML.load(YAML.yaml(test_case_1)) == test_case_1
        @test YAML.load(YAML.yaml(test_case_2)) == test_case_2
        @test YAML.load(YAML.yaml(test_case_3)) == test_case_3
        @test YAML.load(YAML.yaml(test_case_4)) == test_case_4
    end
end

@testset "issue #250" begin
    e = try
        YAML.load("x:\r\n  - z\r\n  y:\r\n")
    catch e
        e
    end

    @test e isa YAML.ParserError
    @test e.problem_mark.line == 3
end

@testset "issue #135" begin
    @test YAML.load(YAML.yaml(Dict("m" => [1 2; 3 4]))) == Dict("m" => [[1, 3], [2, 4]])
    @test YAML.load(YAML.yaml([[1 2; 3 4]])) == [[[1, 3], [2, 4]]]
    @test YAML.load(YAML.yaml(reshape(1:8, 2, 2, 2))) == [[[1, 2], [3, 4]], [[5, 6], [7, 8]]]
    @test YAML.load(YAML.yaml(Dict("m" => zeros(0, 3)))) == Dict("m" => [])
    # a zero-dimensional array is written as the one value it holds
    @test YAML.load(YAML.yaml(fill(1))) == 1
    @test YAML.load(YAML.yaml(Dict("z" => fill(2), "v" => fill([1, 2])))) == Dict("z" => 2, "v" => [1, 2])
    @test YAML.load(YAML.yaml([fill(3), fill(Dict("a" => 4)), fill([5, 6])])) == [3, Dict("a" => 4), [5, 6]]
    @test YAML.load(YAML.yaml(Dict(fill("a\nb") => 1))) == Dict("a\nb" => 1)
    @test YAML.load(YAML.yaml(Dict(fill(fill("a\"b")) => 2))) == Dict("a\"b" => 2)
    @test YAML.load(YAML.yaml(Dict(fill(Symbol("a: b")) => 3))) == Dict("a: b" => 3)
    @test YAML.load(YAML.yaml(Dict(fill([1 2; 3 4]) => 4))) == Dict([[1, 3], [2, 4]] => 4)
end

# int resolver: a leading-zero scalar that isn't valid octal must stay a string,
# not fall into construct_yaml_int's base-8 parse and throw
@testset "int resolver leading zero" begin
    @test YAML.load("00969011030760010060001") == "00969011030760010060001"
    @test YAML.load("0096901103076001006") == "0096901103076001006"
    @test YAML.load("014") == 12          # bare-leading-zero octal still parses
    @test YAML.load("0") == 0
    @test YAML.load("10") == 10
    @test YAML.load("089") == "089"       # leading zero, non-octal digit
    # signed scalars are parsed as base 10, so leading zeros are fine there
    @test YAML.load("-014") === -14
    @test YAML.load("+014") === 14
    @test YAML.load("-089") === -89
    # a dot or exponent marks a float even with leading zeros
    @test YAML.load("01.5") === 1.5
    @test YAML.load("001.5") === 1.5
    @test YAML.load("+01.5") === 1.5
    @test YAML.load("-01.5") === -1.5
    @test YAML.load("00.5") === 0.5
    @test YAML.load("01e2") === 100.0
    @test YAML.load("-01e2") === -100.0
    @test YAML.load("1e5") === 100000.0
    # 0o scalars must still resolve as int so custom int constructors receive them
    ints = Dict{String,Function}("tag:yaml.org,2002:int" => (c, n) -> parse(BigInt, YAML.construct_scalar(c, n)))
    @test YAML.load("0o14", ints) == 12
    @test YAML.load("0o777777777777777777777777", ints) == parse(BigInt, "0o777777777777777777777777")
    # Roman ASDF ID that PyYAML writes unquoted; it threw OverflowError when read as decimal (#252)
    @test YAML.load("observation_id: 0105403008001001001031010001") == Dict("observation_id" => "0105403008001001001031010001")
end

@testset "empty input and null documents" begin
    @test YAML.missing_to_nothing(YAML.MissingDocument()) === nothing
    @test YAML.missing_to_nothing("present") === "present"
    @test YAML.load("") === nothing
    @test isempty(collect(YAML.load_all("")))
    @test isequal(collect(YAML.load_all("null\n---\nnull\n")), [nothing, nothing])
end

@testset "timestamps that are not real dates" begin
    # timestamp-shaped text that is not a real date or time loads as a string, as in Psych and
    # go-yaml, and an explicit timestamp tag on it is an error
    for text in ("2001-13-01", "2024-02-30", "2001-01-01 25:00:00", "2001-01-01t10:61:00Z",
                 "\u0662\u0660\u0660\u0661-\u0660\u0661-\u0660\u0661")
        @test YAML.load("d: " * text) == Dict("d" => text)
        @test_throws YAML.ConstructorError YAML.load("d: !!timestamp " * text)
    end
    @test YAML.load("d: 2024-02-29") == Dict("d" => Date(2024, 2, 29))
    @test YAML.load("d: !!timestamp 2001-01-01 23:59:59") == Dict("d" => DateTime(2001, 1, 1, 23, 59, 59))
end

@testset "quoted scalar termination" begin
    for input in ("a: \"b\"\"", "a: \"\"\"", "\"b\"\"", "\"\"\"", "[\"b\"\"]")
        @test_throws YAML.ScannerError YAML.load(input)
    end
    for (input, expected) in (
        ("a: \"b\"", Dict("a" => "b")),
        ("a: \"\"", Dict("a" => "")),
        ("a: ''", Dict("a" => "")),
        ("a: 'it''s'", Dict("a" => "it's")),
        ("a: ''''", Dict("a" => "'")),
        ("a: \"a\\\"b\"", Dict("a" => "a\"b")),
        ("a: 'a\"\"b'", Dict("a" => "a\"\"b")),
        ("[\"b\", \"\"]", ["b", ""]),
    )
        @test YAML.load(input) == expected
    end
end

@testset "Unicode escapes and literal backslashes" begin
    texts = [
        "Attosecond-resolution Hong\u00adOu-mandel interferometry",
        "format \u061cG",
        "non-BMP \U0001d173G",
        "language tag \U000e0001G",
        "hex follows \u00ada\U0001d173f",
        raw"literal \uad \U1d173 and \\uad",
        raw"dollar $ and backslash \$",
    ]
    for text in texts
        @test YAML.load(YAML.yaml(text)) == text
        @test YAML.load(YAML.yaml([text])) == [text]
        @test YAML.load(YAML.yaml(Dict("value" => text))) == Dict("value" => text)
        key = "key " * text
        @test YAML.load(YAML.yaml(Dict(key => 1))) == Dict(key => 1)
        mktemp() do path, io
            close(io)
            YAML.write_file(path, Dict("value" => text))
            @test YAML.load_file(path) == Dict("value" => text)
        end
    end
end

@testset "escapes beyond the Unicode range" begin
    # as in libyaml, an escape must name a code point no greater than U+10FFFF
    for code in ("00110000", "0b0001F6", "ffffffff")
        @test_throws YAML.ScannerError YAML.load("x: \"\\U$code\"")
    end
    @test YAML.load("\"\\U0010ffff\"") == "\U10ffff"
end

@testset "string keys retain their meaning" begin
    for key in ("null", "Null", "NULL", "~", "key\npart", "key\rpart", "key\tpart",
                "key\0part", "key\u0085part", "key\u2028part", "key\u00adO",
                "normal", "yes", "0")
        expected = Dict{Any,Any}(key => 1, nothing => 2)
        @test YAML.load(YAML.yaml(expected)) == expected
        nested = Dict("nested" => [expected])
        @test YAML.load(YAML.yaml(nested)) == nested
        mktemp() do path, io
            close(io)
            YAML.write_file(path, expected)
            @test YAML.load_file(path) == expected
        end
    end
end

@testset "Symbol and Char values load back as strings" begin
    for x in (Symbol("true"), :null, Symbol("1"), Symbol("a: b"), Symbol("#x"), Symbol("- a"),
              Symbol(""), Symbol("two\nlines"), '-', '#', ':', '"', '\'', '1', ' ', '\t', '\n')
        s = string(x)
        @test YAML.load(YAML.yaml(Dict("k" => x))) == Dict("k" => s)
        @test YAML.load(YAML.yaml([x])) == [s]
        @test YAML.load(YAML.yaml(Dict(x => 1))) == Dict(s => 1)
    end
end

@testset "tuples, sets, missing, and rationals load back as YAML values" begin
    for (x, expected) in (((1, "a: b"), [1, "a: b"]), ((), []), (((1, 2), [3]), [[1, 2], [3]]),
                          (Set(["x"]), ["x"]), (missing, nothing), (1//4, 0.25), (-1//3, -1/3), (1//0, Inf))
        @test isequal(YAML.load(YAML.yaml(x)), expected)
        @test isequal(YAML.load(YAML.yaml(Dict("k" => x))), Dict("k" => expected))
        @test isequal(YAML.load(YAML.yaml([x])), [expected])
    end
    @test YAML.load(YAML.yaml(Dict(missing => 1))) == Dict(nothing => 1)
end

@testset "named tuples, irrationals, complex numbers, and non-string keys load back" begin
    for (x, expected) in (((a = 1, b = "x: y"), Dict("a" => 1, "b" => "x: y")), (NamedTuple(), Dict()),
                          ((a = (b = [1, 2],),), Dict("a" => Dict("b" => [1, 2]))), (pi, Float64(pi)),
                          (1 + 2im, Dict("re" => 1, "im" => 2)), (1.5 - Inf*im, Dict("re" => 1.5, "im" => -Inf)))
        @test isequal(YAML.load(YAML.yaml(x)), expected)
        @test isequal(YAML.load(YAML.yaml(Dict("k" => x))), Dict("k" => expected))
        @test isequal(YAML.load(YAML.yaml([x])), [expected])
    end
    # keys are written as values are; a nonempty collection key is written as an explicit '?' key
    for (k, expected) in ((1.5, 1.5), (Inf, Inf), (NaN, NaN), (1e300, 1e300), (1//2, 0.5), (pi, Float64(pi)),
                          ((1, 2), [1, 2]), ((1, "a: b"), [1, "a: b"]), ([1, 2], [1, 2]), ((), []),
                          (Dict("a" => 1), Dict("a" => 1)), ((a = 1,), Dict("a" => 1)), (1 + 2im, Dict("re" => 1, "im" => 2)))
        @test isequal(YAML.load(YAML.yaml(Dict(k => 1))), Dict(expected => 1))
        @test isequal(YAML.load(YAML.yaml(Dict(k => [Dict("v" => 1)]))), Dict(expected => [Dict("v" => 1)]))
        @test isequal(YAML.load(YAML.yaml(Dict("k" => Dict(k => 1)))), Dict("k" => Dict(expected => 1)))
        @test isequal(YAML.load(YAML.yaml([Dict(k => 1, "z" => 2)])), [Dict(expected => 1, "z" => 2)])
    end
end

@testset "Pair keys and values are written as one-entry mappings" begin
    @test YAML.load(YAML.yaml(Dict((1 => 2) => 3))) == Dict(Dict(1 => 2) => 3)
    @test YAML.load(YAML.yaml(Dict("a" => (1 => 2)))) == Dict("a" => Dict(1 => 2))
end

@testset "flow scalar line folding" begin
    for linebreak in ("\n", "\r\n", "\r", "\u0085"), delimiter in ("'", "\"", "")
        for (count, expected) in ((1, "first second"), (2, "first\nsecond"), (3, "first\n\nsecond"))
            input = "value: " * delimiter * "first  " * repeat(linebreak, count) * "    second" * delimiter * "\n"
            @test YAML.load(input) == Dict("value" => expected)
        end
    end
    for linebreak in ("\u2028", "\u2029"), delimiter in ("'", "\"", "")
        input = "value: " * delimiter * "first" * linebreak * "    second" * delimiter * "\n"
        @test YAML.load(input) == Dict("value" => "first" * linebreak * "second")
    end
    for linebreak in ("\n", "\r\n", "\r", "\u0085")
        @test YAML.load("value: \"first\\" * linebreak * "    second\"\n") == Dict("value" => "firstsecond")
        @test YAML.load("value: 'it''s" * linebreak * "    fine'\n") == Dict("value" => "it's fine")
    end
    @test YAML.load("value: ' first  '\n") == Dict("value" => " first  ")
    @test YAML.load("value: \" first  \"\n") == Dict("value" => " first  ")
end

@testset "long implicit keys and lone CR line breaks" begin
    # YAML allows implicit keys of up to 1024 characters
    for n in (513, 1024)
        @test YAML.load("$("k"^n): 1\n") == Dict("k"^n => 1)
    end
    @test YAML.load("a: 1\rb:\r  c: 2\r") == Dict("a" => 1, "b" => Dict("c" => 2))
    @test YAML.load("- a\r- b\r") == ["a", "b"]
    @test YAML.load("k: |\r  x\r  y\r") == Dict("k" => "x\ny\n")
end

@testset "text after a multi-line quoted scalar" begin
    # a quoted scalar can end at the indentation column, where a key would be required
    for input in ("a:\n  b: \"x\ny\"c", "a:\n  b: 'x\ny'c", "a:\n  b: \"x\ny\"[c]")
        e = try YAML.load(input) catch e; e end
        @test e isa YAML.ParserError && e.problem_mark.line == 3
    end
end

@testset "escapes and quotes count toward key length and marks" begin
    # each character of an escape counts toward the 1024-character implicit key limit
    @test YAML.load("\"$("\\t"^511)\": 1\n") == Dict("\t"^511 => 1)
    @test_throws YAML.ScannerError YAML.load("\"$("\\t"^511)x\": 1\n")
    for (input, column) in (("\"a\\\"b\": [1, 2", 8), ("'a\\\"b': [1, 2", 8), ("\"\\x41\": [1, 2", 8),
                            ("[\"a\n   b\", [1", 7))
        e = try YAML.load(input) catch e; e end
        @test e isa YAML.ParserError && e.context_mark.column == column
    end
    e = try YAML.load("!<tag:x/%C3%A9/%FF> x") catch e; e end
    @test e isa YAML.ScannerError && e.problem_mark.column == 15
end

@testset "control characters in quoted and multiline strings" begin
    controls = ('\0', '\x01', '\a', '\b', '\v', '\f', '\r', '\e', '\x7f', '\u0080', '\u0085', '\u009f', '\u2028', '\u2029')
    for control in controls, text in ("quote \" " * control * " after", "first\nsecond " * control * " after")
        output = YAML.yaml(text)
        @test !occursin(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x84\x86-\x9f]", output)
        @test YAML.load(output) == text
        @test YAML.load(YAML.yaml([text])) == [text]
        @test YAML.load(YAML.yaml(Dict("value" => text))) == Dict("value" => text)
        mktemp() do path, io
            close(io)
            YAML.write_file(path, text)
            @test YAML.load_file(path) == text
        end
    end
    for text in ("first\nsecond", "quote \" with\ta tab")
        @test startswith(YAML.yaml(text), "|-\n")
        @test YAML.load(YAML.yaml(text)) == text
    end
end

@testset "multiline strings with leading spaces" begin
    for text in ("  indented\nnext", " \nafter\nblank", "\n  indented\nnext\n", "  kept\nline\n\n", " \"quoted\"")
        # readers disagree on what a top-level indentation indicator counts from, so these are quoted
        @test startswith(YAML.yaml(text), '"')
        @test YAML.load(YAML.yaml(text)) == text
        @test YAML.load(YAML.yaml(Dict("k" => text))) == Dict("k" => text)
        @test YAML.load(YAML.yaml([Dict("k" => [text])])) == [Dict("k" => [text])]
    end
end

@testset "multiline strings with leading tabs" begin
    # libyaml and go-yaml reject a tab where they detect a block's indentation, so the header states it
    for text in ("\tx\ny", "\n\tx\ny\n", "\t\"quoted\"", "\tkept\nline\n\n")
        @test startswith(YAML.yaml(text), '"')
        @test startswith(YAML.yaml(Dict("k" => text)), "k: |2")
        @test YAML.load(YAML.yaml(text)) == text
        @test YAML.load(YAML.yaml([Dict("k" => [text])])) == [Dict("k" => [text])]
    end
end

@testset "binary integer construction" begin
    for (input, expected) in (("0b0", 0), ("0b1", 1), ("0b1010", 10),
                              ("0b10_01", 9), ("+0b10_01", 9), ("-0b10_01", -9)),
        tag in ("", "!!int ")
        yaml_input = tag * input
        @test YAML.load(yaml_input) === expected
        @test YAML.load("value: " * yaml_input) == Dict("value" => expected)
        mktemp() do path, io
            write(io, yaml_input)
            close(io)
            @test YAML.load_file(path) === expected
        end
    end
    @test_throws YAML.ConstructorError YAML.load("!!int 0b102")
    @test_throws YAML.ConstructorError YAML.load("!!int 0b")
    @test YAML.load("0b102") == "0b102"
    @test YAML.load("0b") == "0b"
    @test YAML.load("0b" * bitstring(typemax(Int))) === typemax(Int)
    @test YAML.load("-0b1" * repeat("0", 8 * sizeof(Int) - 1)) === typemin(Int)
    @test YAML.load("0b1" * repeat("0", 8 * sizeof(Int) - 1)) == Int128(typemax(Int)) + 1
end

@testset "integers beyond Int64" begin
    # as with Julia integer literals, an integer that doesn't fit an Int loads as the first of
    # Int64, Int128, and BigInt that holds it
    for (input, expected) in (("9223372036854775807", typemax(Int64)), ("9223372036854775808", Int128(2)^63),
                              ("-9223372036854775809", -Int128(2)^63 - 1), ("170141183460469231731687303715884105727", typemax(Int128)),
                              ("170141183460469231731687303715884105728", big(2)^127), ("1_000_000_000_000_000_000_000", Int128(10)^21),
                              ("0x10000000000000000", Int128(2)^64), ("0o1" * "0"^21, Int128(2)^63),
                              ("01" * "0"^21, Int128(2)^63), ("-0b1" * "0"^64, -Int128(2)^64),
                              ("0x1" * "0"^32, big(2)^128))
        @test YAML.load(input) == expected && typeof(YAML.load(input)) == typeof(expected)
        @test YAML.load("!!int " * input) == expected
    end
    for x in (Int128(2)^100, -big(10)^50)
        @test YAML.load(YAML.yaml(Dict("k" => x))) == Dict("k" => x)
    end
    @test YAML.load("!!int 09" * "0"^25) == 9 * big(10)^25
    @test_throws YAML.ConstructorError YAML.load("!!int 1 2")
end

@testset "octal integer construction" begin
    for (input, expected) in (("0o0", 0), ("0o14", 12), ("0o777", 511)), tag in ("", "!!int ")
        @test YAML.load(tag * input) === expected
        @test YAML.load("value: " * tag * input) == Dict("value" => expected)
    end
    @test YAML.load("0o8") == "0o8"
end

@testset "leading-zero integer construction" begin
    for (input, expected) in (("012", 10), ("07", 7), ("08", 8), ("019", 19), ("-08", -8)),
            tag in ("", "!!int ")
        # untagged, a non-octal leading-zero scalar stays a string, as in YAML 1.1 (#252)
        expected = tag == "" && input in ("08", "019") ? input : expected
        @test YAML.load(tag * input) === expected
        @test YAML.load("value: " * tag * input) == Dict("value" => expected)
    end
    @test YAML.load("!!int 0_8") === 8
end

@testset "underscore digit separators" begin
    for (input, expected) in (("1_000", 1000), ("-1_000", -1000), ("+1_000", 1000), ("0_8", "0_8"),
                              ("1_000.5", 1000.5), ("-1_000.25", -1000.25), ("1_000e2", 100000.0),
                              (".5_0", 0.5))
        @test YAML.load(input) === expected
        @test YAML.load("value: " * input) == Dict("value" => expected)
    end
    @test YAML.load("_1000") == "_1000"
end

# The resolver tries its patterns only on text that starts with one of the listed characters,
# so no pattern may match text that starts with an ASCII character outside the list.
@testset "implicit resolver first characters" begin
    rests = ["", "0", "1", "00", "_0", ".5", "e5", "x1f", "b1", "o7", "inf", "nan", "rue", "RUE", "alse",
             "ull", "ULL", "es", "o", "n", "ff", "<", "=", "!", "\n", "-01-01", "001-01-01 00:00:00"]
    missed = [string(c, rest) for c in Char(0):Char(127), rest in rests
              if !(c in YAML.IMPLICIT_FIRST_CHARS) &&
                 any(r -> occursin(r[2], string(c, rest)), YAML.default_implicit_resolvers)]
    @test isempty(missed)
    @test YAML.load("- \"\"\n-\n- ~\n- trUE\n- True\n- 0x1f\n- é") == ["", nothing, nothing, "trUE", true, 31, "é"]
end


@testset "StaticConstructor" begin
    static(s, args...) = YAML.load(s, YAML.StaticConstructor(args...))

    s = "a: 1\nb: {c: x, d: [1.5, 2.5]}\ne: [1, two, null]\nf: 2001-12-14\ng: &g {h: 1}\ni: {<<: *g, j: 2}"
    @test static(s) == YAML.load(s)
    @test static(s) isa Dict{String,Any}
    @test static(s)["b"] isa Dict{String,Any}
    @test static("") === nothing
    @test collect(YAML.load_all("a: 1\n---\na: 2", YAML.StaticConstructor())) == [Dict("a" => 1), Dict("a" => 2)]

    @testset "sequence type of $s" for (s, T) in [
        "[1, 2]" => Vector{Int},
        "[1.0, 2.0]" => Vector{Float64},
        "[true, false]" => Vector{Bool},
        "[a, b]" => Vector{String},
        "[{a: 1}, {b: 2}]" => Vector{Dict{String,Any}},
        "[[1, 2], [3]]" => Vector{Vector{Int}},
        "[[1.0], [2.0]]" => Vector{Vector{Float64}},
        "[[a], [b]]" => Vector{Vector{String}},
        "[1, 2.5]" => Vector{Any},
        "[]" => Vector{Any},
    ]
        @test static(s) isa T
        @test static(s) == YAML.load(s)
    end

    @test static("a: {b: 1}", Dict{Symbol,Any}) == Dict(:a => Dict(:b => 1))
    @test static("1: a", Dict{Int,Any}) == Dict(1 => "a")
    @test static("a: b", Dict{String,String}) isa Dict{String,String}
    @test static("b: 1\na: 2", OrderedDict{String,Any}) isa OrderedDict{String,Any}

    @test_throws YAML.ConstructorError static("1: a")
    @test_throws YAML.ConstructorError static("a: 1", Dict{String,String})
    @test_throws YAML.ConstructorError static("a: !custom 1")
    @test_throws YAML.ConstructorError static("a: !!binary aGk=")
    @test_throws YAML.ConstructorError static("a: !!int abc")
    @test_throws YAML.ScannerError YAML.load(IOBuffer(encode("a: 1", "UTF-16LE")), YAML.StaticConstructor())
    @test_throws ArgumentError YAML.StaticConstructor(Dict{Any,Any})
end

end  # module
