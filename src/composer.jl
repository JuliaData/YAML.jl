
struct ComposerError <: Exception
    context::Union{String, Nothing}
    context_mark::Union{Mark, Nothing}
    problem::Union{String, Nothing}
    problem_mark::Union{Mark, Nothing}
    note::Union{String, Nothing}

    function ComposerError(context=nothing, context_mark=nothing,
                           problem=nothing, problem_mark=nothing,
                           note=nothing)
        new(context, context_mark, problem, problem_mark, note)
    end
end

function show(io::IO, error::ComposerError)
    if error.context !== nothing
        print(io, error.context, " at ", error.context_mark, ": ")
    end
    print(io, error.problem, " at ", error.problem_mark)
end


mutable struct Composer{S<:IO}
    input::EventStream{S}
    anchors::Dict{String, Node}
    resolver::Resolver
end

function compose(events::EventStream, resolver::Resolver)
    composer = Composer(events, Dict{String, Node}(), resolver)
    @assert forward!(composer.input) isa StreamStartEvent
    node = compose_document(composer)
    if peek(composer.input) isa StreamEndEvent
        forward!(composer.input)
    else
        @assert peek(composer.input) isa DocumentStartEvent
    end
    node
end


function compose_document(composer::Composer)
    peek(composer.input) isa StreamEndEvent && return missing_document
    @assert forward!(composer.input) isa DocumentStartEvent
    node = compose_node(composer)
    @assert forward!(composer.input) isa DocumentEndEvent
    empty!(composer.anchors)
    node
end

function handle_event(event::AliasEvent, composer::Composer)
    anchor = event.anchor::String
    forward!(composer.input)
    haskey(composer.anchors, anchor) || throw(ComposerError(
            nothing, nothing, "found undefined alias '$(anchor)'", event.start_mark))
    return composer.anchors[anchor]
end

handle_error(event::Event, composer::Composer, anchor::Union{String, Nothing}) =
    anchor !== nothing && haskey(composer.anchors, anchor) && throw(ComposerError(
                "found duplicate anchor '$(anchor)'; first occurance",
                start_mark(composer.anchors[anchor]), "second occurence",
                event.start_mark))

function handle_event(event::ScalarEvent, composer::Composer)
    handle_error(event, composer, event.anchor)
    compose_scalar_node(composer)
end

function handle_event(event::SequenceStartEvent, composer::Composer)
    handle_error(event, composer, event.anchor)
    compose_sequence_node(composer)
end

function handle_event(event::MappingStartEvent, composer::Composer)
    handle_error(event, composer, event.anchor)
    compose_mapping_node(composer)
end

# Name each event type, so the compiler resolves every call without dynamic dispatch.
function compose_node(composer::Composer)::Node
    event = peek(composer.input)
    if event isa AliasEvent
        handle_event(event, composer)
    elseif event isa ScalarEvent
        handle_event(event, composer)
    elseif event isa SequenceStartEvent
        handle_event(event, composer)
    elseif event isa MappingStartEvent
        handle_event(event, composer)
    else
        throw(ComposerError(nothing, nothing, "expected a node, but found the end of a collection or document",
                            event === nothing ? nothing : event.start_mark::Mark))
    end
end


function _compose_scalar_node(event::ScalarEvent, composer::Composer)
    anchor = event.anchor
    tag = event.tag
    if tag === nothing || tag == "!"
        tag = resolve(composer.resolver, ScalarNode,
                      event.value, event.implicit)
    end

    node = ScalarNode(tag, event.value, event.start_mark, event.end_mark,
                      event.style)
    if anchor !== nothing
        composer.anchors[anchor] = node
    end

    node
end

compose_scalar_node(composer::Composer) =
    _compose_scalar_node(forward!(composer.input)::ScalarEvent, composer)

function _compose_sequence_node(start_event::SequenceStartEvent, composer::Composer)
    anchor = start_event.anchor
    tag = start_event.tag
    if tag === nothing || tag == "!"
        tag = resolve(composer.resolver, SequenceNode,
                      nothing, start_event.implicit)
    end

    node = SequenceNode(tag, Node[], start_event.start_mark, nothing,
                        start_event.flow_style)
    if anchor !== nothing
        composer.anchors[anchor] = node
    end

    while true
        event = peek(composer.input)
        (event === nothing || event isa SequenceEndEvent) && break
        push!(node.value, compose_node(composer))
    end

    end_event = forward!(composer.input)::SequenceEndEvent
    node.end_mark = end_event.end_mark

    node
end

compose_sequence_node(composer::Composer) =
    _compose_sequence_node(forward!(composer.input)::SequenceStartEvent, composer)

function _compose_mapping_node(start_event::MappingStartEvent, composer::Composer)
    anchor = start_event.anchor
    tag = start_event.tag
    if tag === nothing || tag == "!"
        tag = resolve(composer.resolver, MappingNode,
                      nothing, start_event.implicit)
    end

    node = MappingNode(tag, Tuple{Node, Node}[], start_event.start_mark, nothing,
                       start_event.flow_style)
    if anchor !== nothing
        composer.anchors[anchor] = node
    end

    while !(peek(composer.input) isa MappingEndEvent)
        item_key = compose_node(composer)
        item_value = compose_node(composer)
        push!(node.value, (item_key, item_value))
    end

    end_event = forward!(composer.input)::MappingEndEvent
    node.end_mark = end_event.end_mark

    node
end

compose_mapping_node(composer::Composer) =
    _compose_mapping_node(forward!(composer.input)::MappingStartEvent, composer)
