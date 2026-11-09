# ==============================================================================
#  Agents
#  Interface:
#      abstract type Agent end
#      decide!(agent, percept) -> Action     one method per agent type
#  decide! receives ONLY a Percept and may update the agent's own memory.
#
#  BDI agents (Guard, Intruder) follow the cycle
#      revise! -> reconsider? -> deliberate! -> execute!
#
#  Depends on: Map, Perception, Pathfinding, BDI
# ==============================================================================
module Agents

using Random
using ..Map
using ..Perception
using ..Pathfinding
using ..BDI

export Agent, decide!, agent_id, planner_calls, describe,
       ScriptedAgent, parse_script, Guard, Intruder, bdi_agents,
       PURSUE_MEMORY, INVESTIGATE_TIMEOUT, PATROL_RADIUS

abstract type Agent end

# Every concrete agent has a field `id` and a method decide!(a, p::Percept).
agent_id(a::Agent) = a.id
function decide! end
planner_calls(::Agent) = 0      # A* calls counted for the metrics
describe(::Agent) = ""          # one-line state for the trace

# ------------------------------------------------------------------------------
# Scripted agent: plays a fixed list of actions, then WAITs (tests and demos).
# ------------------------------------------------------------------------------
mutable struct ScriptedAgent <: Agent
    id::Int
    script::Vector{Action}
    next::Int
end
ScriptedAgent(id::Int, script::Vector{Action}) = ScriptedAgent(id, script, 1)
ScriptedAgent(id::Int, script::AbstractString) = ScriptedAgent(id, parse_script(script))

function decide!(a::ScriptedAgent, ::Percept)
    a.next > length(a.script) && return WAIT
    action = a.script[a.next]
    a.next += 1
    action
end

# One character per turn: N E S W = move, . = WAIT, spaces ignored.
function parse_script(s::AbstractString)
    table = Dict('N' => MOVE_N, 'E' => MOVE_E, 'S' => MOVE_S, 'W' => MOVE_W, '.' => WAIT)
    actions = Action[]
    for ch in s
        ch == ' ' && continue
        haskey(table, ch) || throw(ArgumentError("unknown script character '$ch'"))
        push!(actions, table[ch])
    end
    actions
end

# ------------------------------------------------------------------------------
# Guard: PATROL -> INVESTIGATE -> PURSUE (capture is decided by the environment)
# ------------------------------------------------------------------------------
const PURSUE_MEMORY       = 2    # a sighting this old (turns) still means "pursue"
const INVESTIGATE_TIMEOUT = 10   # turns before giving up an investigation
const PATROL_RADIUS       = 4    # zone = free cells within this many steps of the start

# Knows the walls and its zone, NOT the GridMap (so not the objective).
mutable struct Guard <: Agent
    id::Int
    walls::BitMatrix
    zone::Vector{Pos}
    rng::AbstractRNG
    # --- beliefs ---
    beliefs::GuardBeliefs
    blocked::Bool             # last move failed (from last_pos/last_action)
    last_pos::Pos
    last_action::Action
    # --- intention ---
    kind::Symbol              # :none | :patrol | :investigate | :pursue
    target::Pos
    plan::Vector{Pos}
    since::Int                # turn the intention was adopted (investigate timeout)
    waypoint::Pos             # current patrol waypoint
    alarm_handled::Bool       # the alarm is investigated once
end

function Guard(id::Int, m::GridMap, rng::AbstractRNG)
    start = m.guard_starts[id]
    dist  = bfs_distances(m.walls, start)
    zone  = [p for p in CartesianIndices(m.walls) if dist[p] <= PATROL_RADIUS]
    Guard(id, copy(m.walls), zone, rng, GuardBeliefs(), false, start, WAIT,
          :none, start, Pos[], 0, start, false)
end

describe(g::Guard) = "G$(g.id) $(g.kind)->$(Tuple(g.target))"

function revise!(g::Guard, p::Percept)
    update_beliefs!(g.beliefs, p)
    g.blocked = g.last_action != WAIT && p.pos == g.last_pos
end

# Where the intruder probably is: `steps` free cells ahead of its sighting.
function predict(walls::BitMatrix, s::Sighting, steps::Int)
    q = s.pos
    for _ in 1:steps
        is_free(walls, q + delta(s.facing)) || break
        q += delta(s.facing)
    end
    q
end

# Keep the waypoint until reached, then draw a new one from the zone.
function patrol_waypoint!(g::Guard, pos::Pos)
    while g.waypoint == pos && length(g.zone) > 1
        g.waypoint = rand(g.rng, g.zone)
    end
    g.waypoint
end

function guard_desires(g::Guard, p::Percept)
    ds  = Desire[]
    s   = g.beliefs.intruder
    age = sighting_age(g.beliefs, INTRUDER_ID)
    if s !== nothing && age <= PURSUE_MEMORY
        push!(ds, Desire(:pursue, predict(g.walls, s, age), 3.0))
    end
    if g.kind == :investigate && p.pos != g.target && p.t - g.since < INVESTIGATE_TIMEOUT
        push!(ds, Desire(:investigate, g.target, 2.0))                    # stay committed
    elseif g.kind == :pursue && s !== nothing
        push!(ds, Desire(:investigate, predict(g.walls, s, age), 2.0))    # just lost it
    end
    if g.beliefs.alarm !== nothing && !g.alarm_handled
        push!(ds, Desire(:investigate, last(g.beliefs.alarm), 2.0))
    end
    push!(ds, Desire(:patrol, patrol_waypoint!(g, p.pos), 1.0))
    ds
end

function deliberate!(g::Guard, p::Percept)
    desires = guard_desires(g, p)
    best = desires[argmax(map(d -> d.utility, desires))]
    alarm = g.beliefs.alarm
    alarm !== nothing && best.kind == :investigate && best.target == last(alarm) && (g.alarm_handled = true)
    changed = best.kind != g.kind || best.target != g.target
    if changed
        g.kind, g.target, g.since = best.kind, best.target, p.t
    end
    # plan for a new intention, or again after stepping back (plan dropped)
    if changed || (isempty(g.plan) && p.pos != g.target)
        g.plan = something(astar(g.walls, p.pos, g.target), Pos[])
    end
end

function execute!(g::Guard, p::Percept)
    action = follow_plan!(g.plan, p.pos)
    # bump rule: after a blocked move, step the opposite way and replan later
    if g.blocked
        back = opposite(dir_of(g.last_action))
        action = is_free(g.walls, p.pos + delta(back)) ? move_towards(back) : WAIT
        empty!(g.plan)
    end
    g.last_pos, g.last_action = p.pos, action
    action
end

# Reactive: a guard deliberates every turn (no commitment strategy).
function decide!(g::Guard, p::Percept)
    revise!(g, p)
    deliberate!(g, p)
    execute!(g, p)
end

# ------------------------------------------------------------------------------
# Intruder: knows map, objective and exit. Stage 3: blind commitment only.
# ------------------------------------------------------------------------------
mutable struct Intruder <: Agent
    id::Int
    map::GridMap
    planner_calls::Int
    # --- beliefs ---
    beliefs::IntruderBeliefs  # updated now, read by the Stage 4 strategies
    has_objective::Bool
    # --- intention ---
    kind::Symbol              # :none | :objective | :escape
    target::Pos
    plan::Vector{Pos}
end

# Stage 4 adds :single_minded and :open_minded (and stores the strategy).
function Intruder(m::GridMap; commitment::Symbol = :blind)
    commitment == :blind ||
        throw(ArgumentError("commitment :$commitment not available yet (only :blind)"))
    Intruder(INTRUDER_ID, m, 0, IntruderBeliefs(), false, :none, m.entrance, Pos[])
end

planner_calls(a::Intruder) = a.planner_calls
describe(a::Intruder) = "I $(a.kind)->$(Tuple(a.target))"

function revise!(a::Intruder, p::Percept)
    update_beliefs!(a.beliefs, p)
    p.pos == a.map.objective && (a.has_objective = true)
end

# Blind: think only with no intention or once it is achieved.
reconsider(a::Intruder, p::Percept) = a.kind == :none || p.pos == a.target

intruder_desires(a::Intruder) =
    a.has_objective ? [Desire(:escape, a.map.entrance, 1.0)] :
                      [Desire(:objective, a.map.objective, 1.0)]

function deliberate!(a::Intruder, p::Percept)
    desires = intruder_desires(a)
    best = desires[argmax(map(d -> d.utility, desires))]
    a.kind, a.target = best.kind, best.target
    a.plan = something(astar(a.map.walls, p.pos, a.target), Pos[])
    a.planner_calls += 1
end

execute!(a::Intruder, p::Percept) = follow_plan!(a.plan, p.pos)

function decide!(a::Intruder, p::Percept)
    revise!(a, p)
    reconsider(a, p) && deliberate!(a, p)
    execute!(a, p)
end

# ------------------------------------------------------------------------------
# make_agents for run_episode: intruder + one guard per start cell.
# ------------------------------------------------------------------------------
bdi_agents(m::GridMap, rng::AbstractRNG; commitment::Symbol = :blind) =
    Agent[Intruder(m; commitment); [Guard(i, m, rng) for i in eachindex(m.guard_starts)]]

end # module Agents
