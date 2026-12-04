# ==============================================================================
#  Perception
#  The ONLY bridge from the world to the agents: `perceive` builds the Percept
#  an agent receives; agents never get the WorldState.
#
#  Vision: triangular cone in front of the agent (widths 1, 3, 5 for depth 3).
#  A cone cell is visible if it is in the grid, not a wall, and the Bresenham
#  line to it crosses no wall. Only walls block sight, not agents.
#  The inbox is filled by the Simulation from the Network: the world holds no messages.
#
#  Depends on: Map, Environment, Communication
# ==============================================================================
module Perception

using ..Map
using ..Environment
using ..Communication

export Percept, SeenAgent, perceive,
       bresenham, line_of_sight, cone_cells, visible_cells

# --- Geometry (static map only: reusable by agents on believed positions) -----

# Integer Bresenham line from a to b, endpoints included.
function bresenham(a::Pos, b::Pos)
    r, c   = a[1], a[2]
    r1, c1 = b[1], b[2]
    dr, dc = abs(r1 - r), abs(c1 - c)
    sr, sc = sign(r1 - r), sign(c1 - c)
    err = dc - dr
    cells = [Pos(r, c)]
    while (r, c) != (r1, c1)
        e2 = 2err
        if e2 > -dr; err -= dr; c += sc; end     # column step
        if e2 < dc;  err += dc; r += sr; end     # row step (both = diagonal)
        push!(cells, Pos(r, c))
    end
    cells
end

# No wall strictly between a and b (a diagonal may pass between two walls
# touching at a corner).
line_of_sight(m::GridMap, a::Pos, b::Pos) = all(p -> is_free(m, p), @view bresenham(a, b)[2:end-1])

clockwise(d::Dir) = Dir(mod(Int(d) + 1, 4))

# Cone cells for any facing: k steps forward, |j| <= k-1 steps sideways.
function cone_cells(pos::Pos, facing::Dir, depth::Int)
    f, l = delta(facing), delta(clockwise(facing))
    [pos + k * f + j * l for k in 1:depth for j in -(k - 1):(k - 1)]
end

# Cone cells actually seen (sorted, so deterministic). Walls are never "visible".
visible_cells(m::GridMap, pos::Pos, facing::Dir, depth::Int) =
    sort!([q for q in cone_cells(pos, facing, depth) if is_free(m, q) && line_of_sight(m, pos, q)])

# --- Percept: only immutable values copied out of the world ------------------

struct SeenAgent
    id::Int
    pos::Pos
    facing::Dir
end

struct Percept
    t::Int
    id::Int                       # 0 = intruder, 1..n = guards
    pos::Pos
    facing::Dir
    visible::Vector{Pos}          # cells seen this turn
    seen::Vector{SeenAgent}       # other agents on visible cells, sorted by id
    alarm::Union{Nothing,Pos}     # alarm cell, if fired and visible (it keeps flashing)
    inbox::Vector{Message}        # messages delivered this turn (the agent's mailbox)
end
# Hand-made percepts (tests) come without messages.
Percept(t, id, pos, facing, visible, seen, alarm) = Percept(t, id, pos, facing, visible, seen, alarm, Message[])

function perceive(w::WorldState, id::Int; inbox::Vector{Message} = Message[])
    a = agent_state(w, id)
    depth = id == INTRUDER_ID ? w.params.intruder_vision_depth : w.params.guard_vision_depth
    visible = visible_cells(w.map, a.pos, a.facing, depth)
    seen = [SeenAgent(o.id, o.pos, o.facing) for o in [w.intruder; w.guards]
            if o.id != id && o.pos in visible]
    alarm = isempty(w.alarms) ? nothing : last(first(w.alarms))
    Percept(w.t, id, a.pos, a.facing, visible, seen, alarm in visible ? alarm : nothing, inbox)
end

end # module Perception
