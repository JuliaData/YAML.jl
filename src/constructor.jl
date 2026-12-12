
struct ConstructorError <: Exception
    context::Union{String, Nothing}
    context_mark::Union{Mark, Nothing}
    problem::Union{String, Nothing}
    problem_mark::Union{Mark, Nothing}
    note::Union{String, Nothing}

    function ConstructorError(context=nothing, context_mark=nothing,
                              problem=nothing, problem_mark=nothing,
                              note=nothing)
        new(context, context_mark, problem, problem_mark, note)
    end

end

function show(io::IO, error::ConstructorError)
    if error.context !== nothing
        print(io, error.context, " at ", error.context_mark, ": ")
    end
    print(io, error.problem, " at ", error.problem_mark)
end


# `D` is `Nothing` when the functions in the tables construct the values. Otherwise it is the
# dictionary type of a constructor made by `StaticConstructor`, which does not use the tables.
mutable struct Constructor{D}
    constructed_objects::IdDict{Node, Any}
    recursive_objects::IdDict{Node, Nothing}
    yaml_constructors::Dict{Union{String, Nothing}, Function}
    yaml_multi_constructors::Dict{Union{String, Nothing}, Function}

    function Constructor(single_constructors = Dict(), multi_constructors = Dict())
        new{Nothing}(IdDict{Node, Any}(), IdDict{Node, Nothing}(),
            convert(Dict{Union{String, Nothing},Function}, single_constructors),
            convert(Dict{Union{String, Nothing},Function}, multi_constructors))
    end

    function Constructor{D}() where {D<:AbstractDict}
        new{D}(IdDict{Node, Any}(), IdDict{Node, Nothing}(),
            Dict{Union{String, Nothing},Function}(),
            Dict{Union{String, Nothing},Function}())
    end
end


function add_constructor!(func::Function, constructor::Constructor{Nothing}, tag::Union{String, Nothing})
    constructor.yaml_constructors[tag] = func
    constructor
end

function add_multi_constructor!(func::Function, constructor::Constructor{Nothing}, tag::Union{String, Nothing})
    constructor.yaml_multi_constructors[tag] = func
    constructor
end

Constructor(::Nothing) = Constructor(Dict{String,Function}())
SafeConstructor(constructors::Dict = Dict(), multi_constructors::Dict = Dict()) = Constructor(merge(copy(default_yaml_constructors), constructors), multi_constructors)

token_stream(input::IO, ::Constructor) = TokenStream(input)

function construct_document(constructor::Constructor, @nospecialize(node::Node))
    data = construct_object(constructor, node)
    empty!(constructor.constructed_objects)
    empty!(constructor.recursive_objects)
    data
end

function construct_object(constructor::Constructor, @nospecialize(node::Node))
    if haskey(constructor.constructed_objects, node)
        return constructor.constructed_objects[node]
    end

    if haskey(constructor.recursive_objects, node)
        throw(ConstructorError(nothing, nothing,
                               "found unconstructable recursive node",
                               start_mark(node)))
    end

    constructor.recursive_objects[node] = nothing
    data = construct_tagged(constructor, node)

    # TODO: Handle generators/iterators

    constructor.constructed_objects[node] = data
    delete!(constructor.recursive_objects, node)

    data
end

# Construct the value of a node with the function that the tables hold for its tag.
function construct_tagged(constructor::Constructor, node::Node)
    node_constructor = nothing
    tag_suffix = nothing
    if haskey(constructor.yaml_constructors, node.tag)
        node_constructor = constructor.yaml_constructors[node.tag]
    else
        for (tag_prefix, node_const) in constructor.yaml_multi_constructors
            if tag_prefix !== nothing && startswith(node.tag, tag_prefix)
                tag_suffix = node.tag[length(tag_prefix) + 1:end]
                node_constructor = node_const
                break
            end
        end

        if node_constructor === nothing
            if haskey(constructor.yaml_multi_constructors, nothing)
                tag_suffix = node.tag
                node_constructor = constructor.yaml_multi_constructors[nothing]
            elseif haskey(constructor.yaml_constructors, nothing)
                node_constructor = constructor.yaml_constructors[nothing]
            elseif node isa ScalarNode
                node_constructor = construct_scalar
            elseif node isa SequenceNode
                node_constructor = construct_sequence
            elseif node isa MappingNode
                node_constructor = construct_mapping
            end
        end
    end

    if tag_suffix === nothing
        node_constructor(constructor, node)
    else
        node_constructor(constructor, tag_suffix, node)
    end
end


function construct_scalar(constructor::Constructor, node::Node)
    if !(node isa ScalarNode)
        throw(ConstructorError(nothing, nothing,
                               "expected a scalar node, but found $(typeof(node))",
                               node.start_mark))
    end
    node.value
end


function construct_sequence(constructor::Constructor, node::Node)
    if !(node isa SequenceNode)
        throw(ConstructorError(nothing, nothing,
                               "expected a sequence node, but found $(typeof(node))",
                               node.start_mark))
    end

    [construct_object(constructor, child) for child in node.value]
end


# Returns true if a merge tag was used and false otherwise.
function flatten_mapping(node::MappingNode)
    merge = Tuple{Node, Node}[]
    index = 1
    while index <= length(node.value)
        key_node, value_node = node.value[index]
        key_tag = key_node.tag::String
        if key_tag == "tag:yaml.org,2002:merge"
            node.value = node.value[setdiff(axes(node.value, 1), index)]
            if value_node isa MappingNode
                flatten_mapping(value_node)
                append!(merge, value_node.value)
            elseif value_node isa SequenceNode
                submerge = Vector{Tuple{Node, Node}}[]
                for subnode in value_node.value
                    if !(subnode isa MappingNode)
                        throw(ConstructorError("while constructing a mapping",
                                               node.start_mark,
                                               "expected a mapping node, but found $(typeof(subnode))",
                                               start_mark(subnode)))
                    end
                    flatten_mapping(subnode)
                    push!(submerge, subnode.value)
                    for value in reverse(submerge)
                        append!(merge, value)
                    end
                end
            end
        elseif key_tag == "tag:yaml.org,2002:value"
            setfield!(key_node, :tag, "tag:yaml.org,2002:str")
            index += 1
        else
            index += 1
        end
    end

    if !isempty(merge)
        node.value = vcat(merge, node.value)
        return true
    end

    return false
end


function construct_mapping(dicttype::Union{Type,Function}, constructor::Constructor, node::Node; strict_unique_keys::Bool=false)
    if !(node isa MappingNode)
        throw(ConstructorError(nothing, nothing,
                               "expected a mapping node, but found $(typeof(node))",
                               node.start_mark))
    end

    # If the mapping was constructed with a merge tag, skip the later
    # test for duplicates, since it is a key part of the merging
    # functionality that selected values can be changed.
    #
    # (Ideally uniqueness would still be tested for the keys outside
    # of the merge tags, but that would require more intricate changes
    # to the code.)
    merged_mapping = flatten_mapping(node)
    mapping = dicttype()
    for (key_node, value_node) in node.value
        key = construct_object(constructor, key_node)
        value = construct_object(constructor, value_node)
        if !(value isa keytype(mapping))
            try
                key = keytype(mapping)(key) # try to cast
            catch
                throw(ConstructorError(nothing, nothing,
                                       "Cannot cast $key to the key type of $dicttype",
                                       node.start_mark))
            end
        end
        try
            if !merged_mapping && haskey(mapping, key)
                strict_unique_keys ? error("Duplicate key `$(key)` detected in mapping.") : @error "Duplicate key detected in mapping" node key
            end
            mapping[key] = value
        catch
            throw(ConstructorError(nothing, nothing,
                                   "Cannot store $key=>$value in $dicttype",
                                   node.start_mark))
        end
    end
    mapping
end

construct_mapping(constructor::Constructor, node::Node) = construct_mapping(Dict{Any,Any}, constructor, node)

# create a construct_mapping instance for a specific dicttype
custom_mapping(dicttype::Type{D}) where D <: AbstractDict =
    (constructor::Constructor, node::Node) -> construct_mapping(dicttype, constructor, node)
function custom_mapping(dicttype::Function)
    dicttype_test = try dicttype() catch
        throw(ArgumentError("The dicttype Function cannot be called without arguments"))
    end
    if !(dicttype_test isa AbstractDict)
        throw(ArgumentError("The dicttype Function does not return an AbstractDict"))
    end
    return (constructor::Constructor, node::Node) -> construct_mapping(dicttype, constructor, node)
end


function construct_yaml_null(constructor::Constructor, node::Node)
    construct_scalar(constructor, node)
    nothing
end


const bool_values = Dict(
    "yes"   => true,
    "no"    => false,
    "true"  => true,
    "false" => false,
    "on"    => true,
    "off"   => false )


# Convert a scalar node's text with `parse_text`. Text that it rejects, such as `!!int abc`,
# does not fit the node's tag, so it raises a ConstructorError at the node.
function construct_parsed_scalar(parse_text::Function, constructor::Constructor, node::Node)
    value = construct_scalar(constructor, node)
    try
        return parse_text(value)
    catch e
        e isa InterruptException && rethrow()
        throw(ConstructorError(nothing, nothing,
            "could not convert $(repr(value)) to $(node.tag)", node.start_mark))
    end
end


construct_yaml_bool(constructor::Constructor, node::Node) =
    construct_parsed_scalar(value -> bool_values[lowercase(value)], constructor, node)


construct_yaml_int(constructor::Constructor, node::Node) =
    construct_parsed_scalar(parse_yaml_int, constructor, node)

function parse_yaml_int(value::AbstractString)
    value = lowercase(replace(value, "_" => ""))

    if in(':', value)
        # TODO
        #throw(ConstructorError(nothing, nothing,
            #"sexagesimal integers not yet implemented", node.start_mark))
        @warn "sexagesimal integers not yet implemented. Returning String."
        return value
    end

    if startswith(value, "0b") || startswith(value, "+0b") || startswith(value, "-0b")
        return parse_int(replace(value, "0b" => "", count = 1), 2)
    elseif length(value) > 2 && value[1] == '0' && (value[2] == 'x' || value[2] == 'X')
        return parse_int(value[3:end], 16)
    elseif startswith(value, "0o")
        return parse_int(value[3:end], 8)
    elseif length(value) > 1 && value[1] == '0'
        # A leading zero marks a YAML 1.1 octal integer. With an 8 or 9 it is
        # decimal, as YAML 1.2 reads every leading-zero integer.
        return parse_int(value, all(c -> '0' <= c <= '7', value) ? 8 : 10)
    else
        return parse_int(value, 10)
    end
end

# Parse an integer as an Int, or as the first of Int64, Int128, and BigInt that holds it, as
# Julia reads integer literals. GMP skips whitespace, so only digit text reaches BigInt.
function parse_int(value::AbstractString, base::Int)
    x = tryparse(Int, value, base = base)
    x === nothing || return x
    x = tryparse(Int64, value, base = base)
    x === nothing || return x
    x = tryparse(Int128, value, base = base)
    x === nothing || return x
    if occursin(r"^[-+]?[0-9a-f]+$", value)
        x = tryparse(BigInt, value, base = base)
        x === nothing || return x
    end
    return parse(Int, value, base = base)
end


construct_yaml_float(constructor::Constructor, node::Node) =
    construct_parsed_scalar(parse_yaml_float, constructor, node)

function parse_yaml_float(value::AbstractString)
    value = lowercase(replace(value, "_" => ""))

    if in(':', value)
        # TODO
        # throw(ConstructorError(nothing, nothing,
        #     "sexagesimal floats not yet implemented", node.start_mark))
        @warn "sexagesimal floats not yet implemented. Returning String."
        return value
    end

    if value == ".nan"
        return NaN
    end

    m = match(r"^([+\-]?)\.inf$", value)
    if m !== nothing
        if m.captures[1] == "-"
            return -Inf
        else
            return Inf
        end
    end

    x = tryparse(Float64, value)
    x === nothing || return x
    # Julia rejects a decimal that rounds to zero or infinity, where YAML readers return
    # 0.0 or Inf, so round it through BigFloat. Other text, such as MPFR's 0b and @ forms,
    # fails with Float64's parse error.
    if occursin(r"^[-+]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:e[-+]?[0-9]+)?$", value)
        return Float64(parse(BigFloat, value))
    end
    return parse(Float64, value)
end


const timestamp_pat =
    r"^([0-9]{4})-        (?# year)
       ([0-9][0-9]?)-     (?# month)
       ([0-9][0-9]?)      (?# day)
      (?:
        (?:[Tt]|[ \t]+)
        ([0-9][0-9]?):    (?# hour)
        ([0-9][0-9]):     (?# minute)
        ([0-9][0-9])      (?# second)
        (?:\.([0-9]*))?   (?# fraction)
        (?:
          [ \t]*(Z|(?:[+\-])([0-9][0-9]?)
            (?:
                :([0-9][0-9])
            )?)
        )?
      )?$"x


function construct_yaml_timestamp(constructor::Constructor, node::Node)
    value = construct_scalar(constructor, node)
    t = parse_timestamp(value)
    if t === nothing
        throw(ConstructorError(nothing, nothing,
            "could not make sense of timestamp format", node.start_mark))
    end
    return t
end

# Parse timestamp text as a Date or DateTime. Return nothing when the text is not a timestamp or
# names an impossible date or time, such as 2001-13-01.
function parse_timestamp(value::AbstractString)
    mat = match(timestamp_pat, value)
    mat === nothing && return nothing

    try
        yr = parse(Int, mat.captures[1])
        mn = parse(Int, mat.captures[2])
        dy = parse(Int, mat.captures[3])

        if mat.captures[4] === nothing
            return Date(yr, mn, dy)
        end

        h = parse(Int, mat.captures[4])
        m = parse(Int, mat.captures[5])
        s = parse(Int, mat.captures[6])

        if mat.captures[7] === nothing
            return DateTime(yr, mn, dy, h, m, s)
        end

        ms = 0
        if mat.captures[7] !== nothing
            for i in 1:3
                digit = i <= length(mat.captures[7]) ? mat.captures[7][i] - '0' : 0
                ms = 10ms + digit
            end
        end

        delta_hr = 0
        delta_mn = 0

        if mat.captures[9] !== nothing
            delta_hr = parse(Int, mat.captures[9])
        end

        if mat.captures[10] !== nothing
            delta_mn = parse(Int, mat.captures[10])
        end

        # TODO: Also, I'm not sure if there is a way to numerically set the timezone
        # in Calendar.

        return DateTime(yr, mn, dy, h, m, s, ms)
    catch e
        e isa ArgumentError || rethrow()
        return nothing
    end
end


function construct_yaml_omap(constructor::Constructor, node::Node)
    throw(ConstructorError(nothing, nothing,
        "omap type not yet implemented", node.start_mark))
end


function construct_yaml_pairs(constructor::Constructor, node::Node)
    throw(ConstructorError(nothing, nothing,
        "pairs type not yet implemented", node.start_mark))
end


function construct_yaml_set(constructor::Constructor, node::Node)
    throw(ConstructorError(nothing, nothing,
        "set type not yet implemented", node.start_mark))
end


function construct_yaml_str(constructor::Constructor, node::Node)
    string(construct_scalar(constructor, node))
end


function construct_yaml_seq(constructor::Constructor, node::Node)
    construct_sequence(constructor, node)
end


function construct_yaml_map(constructor::Constructor, node::Node)
    construct_mapping(constructor, node)
end


function construct_yaml_object(constructor::Constructor, node::Node)
    throw(ConstructorError(nothing, nothing,
        "object type not yet implemented", node.start_mark))
end


function construct_undefined(constructor::Constructor, node::Node)
    throw(ConstructorError(nothing, nothing,
        "could not determine a constructor for the tag '$(node.tag)'",
        node.start_mark))
end


construct_yaml_binary(constructor::Constructor, node::Node) =
    construct_parsed_scalar(value -> base64decode(replace(value, "\n" => "")), constructor, node)

const default_yaml_constructors = Dict{Union{String, Nothing}, Function}(
        "tag:yaml.org,2002:null"      => construct_yaml_null,
        "tag:yaml.org,2002:bool"      => construct_yaml_bool,
        "tag:yaml.org,2002:int"       => construct_yaml_int,
        "tag:yaml.org,2002:float"     => construct_yaml_float,
        "tag:yaml.org,2002:binary"    => construct_yaml_binary,
        "tag:yaml.org,2002:timestamp" => construct_yaml_timestamp,
        "tag:yaml.org,2002:omap"      => construct_yaml_omap,
        "tag:yaml.org,2002:pairs"     => construct_yaml_pairs,
        "tag:yaml.org,2002:set"       => construct_yaml_set,
        "tag:yaml.org,2002:str"       => construct_yaml_str,
        "tag:yaml.org,2002:seq"       => construct_yaml_seq,
        "tag:yaml.org,2002:map"       => construct_yaml_map,
        nothing                       => construct_undefined,
    )
