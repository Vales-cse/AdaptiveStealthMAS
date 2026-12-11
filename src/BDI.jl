# =============================================================================
#  BDI
#  Beliefs (updated ONLY from Percepts, never forget on their own), desires
#  and plan following. Intentions and the cycle live in Agents.

#  Depends on: Map, Perception, Communication
# ===========================================================================
module BDI

using ..Map
using ..Perception
using ..Communication

export Sighting, GuardBeliefs, IntruderBeliefs, update_beliefs!, last_known, sighting_age,
       update_danger!, guard_footprint,
       Desire, follow_plan!

struct Sighting
    pos::Pos
    facing::Union{Nothing,Dir}              # nothing when it comes from a message
    t::Int                                  # turn of the sighting
end

mutable struct GuardBeliefs
    t::Int                                  # turn of the last update
    intruder::Union{Nothing,Sighting}       # last known intruder position
    alarm::Union{Nothing,Tuple{Int,Pos}}    # (turn first seen or reported, cell)
end
GuardBeliefs() = GuardBeliefs(0, nothing, nothing)

mutable struct IntruderBeliefs
    t::Int
    guards::Dict{Int,Sighting}              # guard id -> last sighting
    danger::Matrix{Float64}                 # believed danger of each cell, in [0, 1]
end
IntruderBeliefs() = IntruderBeliefs(0, Dict{Int,Sighting}(), zeros(GRID_SIZE, GRID_SIZE))

# Seeing an agent replaces its sighting; not seeing it keeps the old one.
# Messages first (sent at t-1), then my own eyes, which are always the newest, I think is the most logic
function update_beliefs!(b::GuardBeliefs, p::Percept)
    b.t = p.t
    for m in p.inbox
        receive!(b, Val(m.type), m)
    end
    for s in p.seen
        s.id == INTRUDER_ID && (b.intruder = Sighting(s.pos, s.facing, p.t))
    end
    b.alarm === nothing && p.alarm !== nothing && (b.alarm = (p.t, p.alarm))
    b
end

# One method per message type, so a message informs, the guard decides then
function receive!(b::GuardBeliefs, ::Val{:intruder_detected}, m::Message)
    (b.intruder === nothing || m.t > b.intruder.t) && (b.intruder = Sighting(m.pos, nothing, m.t))   # only if newer
    b
end

function receive!(b::GuardBeliefs, ::Val{:sensor_alert}, m::Message)
    b.alarm === nothing && (b.alarm = (m.t, m.pos))
    b
end

function update_beliefs!(b::IntruderBeliefs, p::Percept)
    b.t = p.t
    for s in p.seen
        b.guards[s.id] = Sighting(s.pos, s.facing, p.t)
    end
    b
end

# ----- Danger map (for intruder) ------------------------------------------
# Free cells a seen guard threatens: cells within reach + its believed cone.
function guard_footprint(m::GridMap, pos::Pos, facing::Dir, reach::Int, depth::Int)
    near = [q for q in CartesianIndices(m.walls) if is_free(m, q) && manhattan(pos, q) <= reach]
    union(near, visible_cells(m, pos, facing, depth))
end

# Decay everything, then set the footprint of guards seen now to 1
# (a cell marked "a" turns ago is worth decay^a).
function update_danger!(b::IntruderBeliefs, m::GridMap, p::Percept, decay::Float64,
                        reach::Int, depth::Int)
    b.danger .*= decay
    for s in p.seen
        b.danger[guard_footprint(m, s.pos, s.facing, reach, depth)] .= 1.0
    end
    b
end

last_known(b::GuardBeliefs, id::Int)    = id == INTRUDER_ID ? b.intruder : nothing
last_known(b::IntruderBeliefs, id::Int) = get(b.guards, id, nothing)

# Turns since the last sighting (nothing if never seen).
sighting_age(b, id::Int) = (s = last_known(b, id)) === nothing ? nothing : b.t - s.t

# --- Desires and plans --------------------------------------------------------

struct Desire
    kind::Symbol          # guards: :patrol | :investigate | :pursue; intruder: :objective | :escape | :evade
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
