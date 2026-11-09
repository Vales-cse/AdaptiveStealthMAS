# ==============================================================================
#  BDI
#  Beliefs (updated ONLY from Percepts, never forget on their own), desires
#  and plan following. Intentions and the cycle live in Agents.
#
#  Depends on: Map, Perception
# ==============================================================================
module BDI

using ..Map
using ..Perception

export Sighting, GuardBeliefs, IntruderBeliefs, update_beliefs!, last_known, sighting_age,
       Desire, follow_plan!

struct Sighting
    pos::Pos
    facing::Dir
    t::Int                                  # turn of the sighting
end

mutable struct GuardBeliefs
    t::Int                                  # turn of the last update
    intruder::Union{Nothing,Sighting}       # last known intruder position
    alarm::Union{Nothing,Tuple{Int,Pos}}    # (turn first seen, cell)
end
GuardBeliefs() = GuardBeliefs(0, nothing, nothing)

mutable struct IntruderBeliefs
    t::Int
    guards::Dict{Int,Sighting}              # guard id -> last sighting
end
IntruderBeliefs() = IntruderBeliefs(0, Dict{Int,Sighting}())

# Seeing an agent replaces its sighting; not seeing it keeps the old one.
function update_beliefs!(b::GuardBeliefs, p::Percept)
    b.t = p.t
    for s in p.seen
        s.id == INTRUDER_ID && (b.intruder = Sighting(s.pos, s.facing, p.t))
    end
    b.alarm === nothing && p.alarm !== nothing && (b.alarm = (p.t, p.alarm))
    b
end

function update_beliefs!(b::IntruderBeliefs, p::Percept)
    b.t = p.t
    for s in p.seen
        b.guards[s.id] = Sighting(s.pos, s.facing, p.t)
    end
    b
end

last_known(b::GuardBeliefs, id::Int)    = id == INTRUDER_ID ? b.intruder : nothing
last_known(b::IntruderBeliefs, id::Int) = get(b.guards, id, nothing)

# Turns since the last sighting (nothing if never seen).
sighting_age(b, id::Int) = (s = last_known(b, id)) === nothing ? nothing : b.t - s.t

# --- Desires and plans ----------------------------------------------------------

struct Desire
    kind::Symbol          # guards: :patrol | :investigate | :pursue; intruder: :objective | :escape
    target::Pos
    utility::Float64
end

# Follow the plan without replanning: drop reached cells, step to the next one.
function follow_plan!(plan::Vector{Pos}, pos::Pos)
    while !isempty(plan) && plan[1] == pos
        popfirst!(plan)
    end
    isempty(plan) ? WAIT : action_towards(pos, plan[1])
end

end # module BDI
