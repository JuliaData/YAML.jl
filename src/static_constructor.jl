"""
    StaticConstructor(dicttype = Dict{String,Any})

Return a constructor whose set of tags and value types is fixed, so that the compiler can
resolve every call that loading makes. Use it to load YAML in a program that JuliaC compiles
with `--trim=safe`:

    YAML.load_file("input.yaml", YAML.StaticConstructor())

It reads the same tags as the default constructor, with these differences:

* Mappings load as `dicttype`, which must have concrete key and dictionary types. A
  `Dict{Any,Any}` cannot be used in a trimmed program, because hashing a key of unknown type
  needs dynamic dispatch. A `Symbol` key type accepts text keys. Otherwise, a key or value that
  is not already of the dictionary's type raises a `ConstructorError`.
* A sequence loads as a `Vector{T}` when all its elements are of one type `T` among `Int`,
  `Float64`, `Bool`, `String`, `dicttype`, `Vector{Int}`, `Vector{Float64}` and
  `Vector{String}`. Any other sequence loads as a `Vector{Any}`.
* Custom tags and `!!binary` are not supported.
* The input must be UTF-8.
"""
function StaticConstructor(::Type{D} = Dict{String,Any}) where {D<:AbstractDict}
    isconcretetype(D) && isconcretetype(keytype(D)) ||
        throw(ArgumentError("StaticConstructor needs a concrete dictionary type with a concrete key type"))
    return Constructor{D}()
end

function token_stream(input::IO, ::Constructor{<:AbstractDict})
    encoding = encoding_name(input)
    encoding == "UTF-8" || throw(ScannerError(nothing, nothing,
        "StaticConstructor reads only UTF-8, but the input is $(encoding)", Mark(1, 1, 0)))
    TokenStream(input, encoding)
end

# Name each node type, so the functions below are compiled for concrete nodes.
function construct_tagged(constructor::Constructor{<:AbstractDict}, @nospecialize(node::Node))
    if node isa ScalarNode
        construct_default(constructor, node)
    elseif node isa SequenceNode
        construct_default(constructor, node)
    else
        construct_default(constructor, node::MappingNode)
    end
end

# The same tags as `default_yaml_constructors`. The functions are called by name, because a call
# to a function taken from the table would be dynamic.
function construct_default(constructor::Constructor, node::Node)
    tag = node.tag
    if tag == "tag:yaml.org,2002:null"
        construct_yaml_null(constructor, node)
    elseif tag == "tag:yaml.org,2002:bool"
        construct_yaml_bool(constructor, node)
    elseif tag == "tag:yaml.org,2002:int"
        construct_yaml_int(constructor, node)
    elseif tag == "tag:yaml.org,2002:float"
        construct_yaml_float(constructor, node)
    elseif tag == "tag:yaml.org,2002:binary"
        construct_yaml_binary(constructor, node)
    elseif tag == "tag:yaml.org,2002:timestamp"
        construct_yaml_timestamp(constructor, node)
    elseif tag == "tag:yaml.org,2002:omap"
        construct_yaml_omap(constructor, node)
    elseif tag == "tag:yaml.org,2002:pairs"
        construct_yaml_pairs(constructor, node)
    elseif tag == "tag:yaml.org,2002:set"
        construct_yaml_set(constructor, node)
    elseif tag == "tag:yaml.org,2002:str"
        construct_yaml_str(constructor, node)
    elseif tag == "tag:yaml.org,2002:seq"
        construct_yaml_seq(constructor, node)
    elseif tag == "tag:yaml.org,2002:map"
        construct_yaml_map(constructor, node)
    else
        construct_undefined(constructor, node)
    end
end

# Base64 and StringEncodings, which the default constructor uses for `!!binary` and for input
# that is not UTF-8, make dynamic calls.
construct_yaml_binary(::Constructor{<:AbstractDict}, node::Node) =
    throw(ConstructorError(nothing, nothing,
                           "StaticConstructor does not support binary values", node.start_mark))

function construct_sequence(constructor::Constructor{D}, node::Node) where {D<:AbstractDict}
    if !(node isa SequenceNode)
        throw(ConstructorError(nothing, nothing, "expected a sequence node", node.start_mark))
    end
    data = Any[]
    for child in node.value
        push!(data, construct_object(constructor, child))
    end
    narrow_eltype(data, D)
end

function narrow_eltype(data::Vector{Any}, ::Type{D}) where {D<:AbstractDict}
    isempty(data) && return data
    x = first(data)
    if x isa Int
        convert_elements(Int, data)
    elseif x isa Float64
        convert_elements(Float64, data)
    elseif x isa Bool
        convert_elements(Bool, data)
    elseif x isa String
        convert_elements(String, data)
    elseif x isa D
        convert_elements(D, data)
    elseif x isa Vector{Int}
        convert_elements(Vector{Int}, data)
    elseif x isa Vector{Float64}
        convert_elements(Vector{Float64}, data)
    elseif x isa Vector{String}
        convert_elements(Vector{String}, data)
    else
        data
    end
end

# Copy `data` to a `Vector{T}`, or return it unchanged when an element is not a `T`.
function convert_elements(::Type{T}, data::Vector{Any}) where {T}
    result = T[]
    for x in data
        x isa T || return data
        push!(result, x)
    end
    result
end

function construct_mapping(constructor::Constructor{D}, node::Node) where {D<:AbstractDict}
    if !(node isa MappingNode)
        throw(ConstructorError(nothing, nothing, "expected a mapping node", node.start_mark))
    end

    # As in the default constructor, keys that a merge tag brings in may be repeated.
    merged_mapping = flatten_mapping(node)
    mapping = D()
    for (key_node, value_node) in node.value
        key = construct_key(keytype(D), constructor, key_node)
        value = construct_object(constructor, value_node)
        if !(value isa valtype(D))
            throw(ConstructorError(nothing, nothing,
                                   "the value does not fit the value type of the dictionary",
                                   start_mark(value_node)))
        end
        if !merged_mapping && haskey(mapping, key)
            @error "Duplicate key detected in mapping" node key
        end
        mapping[key] = value
    end
    mapping
end

function construct_key(::Type{K}, constructor::Constructor, @nospecialize(node::Node)) where {K}
    key = construct_object(constructor, node)
    key isa K && return key
    K === Symbol && key isa String && return Symbol(key)
    throw(ConstructorError(nothing, nothing,
                           "the key does not fit the key type of the dictionary",
                           start_mark(node)))
end
