
abstract type Node end

mutable struct ScalarNode <: Node
    tag::String
    value::String
    start_mark::Union{Mark, Nothing}
    end_mark::Union{Mark, Nothing}
    style::Union{Char, Nothing}
end


mutable struct SequenceNode <: Node
    tag::String
    value::Vector{Node}
    start_mark::Union{Mark, Nothing}
    end_mark::Union{Mark, Nothing}
    flow_style::Bool
end


mutable struct MappingNode <: Node
    tag::String
    value::Vector{Tuple{Node, Node}}
    start_mark::Union{Mark, Nothing}
    end_mark::Union{Mark, Nothing}
    flow_style::Bool
end

# Where a node of any type starts, with the type that the compiler cannot infer for a `Node`.
start_mark(@nospecialize(node::Node)) = node.start_mark::Union{Mark, Nothing}
