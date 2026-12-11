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
#  Depends on: Map, Communication, Perception, Pathfinding, BDI
# ==============================================================================
module Agents

using Random
using ..Map
using ..Communication
using ..Perception
using ..Pathfinding
using ..BDI

export Agent, decide!, agent_id, planner_calls, mind_changes, take_messages!, describe,
       ScriptedAgent, parse_script, Guard, Intruder, IntruderParams, COMMITMENTS, bdi_agents,
       GuardParams

abstract type Agent end

# Every concrete agent has a field `id` and a method decide!(a, p::Percept).
agent_id(a::Agent) = a.id
function decide! end
planner_calls(::Agent) = 0              # A* calls counted for the metrics
mind_changes(::Agent) = 0               # intentions changes counted for the metrics, per agent type (I remembered from the classes, useful)
take_messages!(::Agent) = Message[]     # messages sent this turn, collected by the Simulation
describe(::Agent) = ""                  # one-line state for the trace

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
# I noticed a params struct is better than constants for testing and fast changes,
# so guards get one too! (same idea as IntruderParams)
Base.@kwdef struct GuardParams
    pursue_memory::Int       = 2        # a sighting this old (turns) still means "pursue"
    investigate_timeout::Int = 10       # turns before giving up an investigation (no measured effect... investigations reach their target first)
    patrol_radius::Int       = 4        # zone = free cells within this many steps of the start
    communicate::Bool        = false    # report sightings and the alarm to the other guards
end

# Knows the walls and its zone, NOT the GridMap (so not the objective).
mutable struct Guard <: Agent
    id::Int
    walls::BitMatrix
    zone::Vector{Pos}
    rng::AbstractRNG
    params::GuardParams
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
    mind_changes::Int         # mode switches (patrol/investigate/pursue)
    outbox::Vector{Message}
end

function Guard(id::Int, m::GridMap, rng::AbstractRNG; params::GuardParams = GuardParams())
    start = m.guard_starts[id]
    dist  = bfs_distances(m.walls, start)
    zone  = [p for p in CartesianIndices(m.walls) if dist[p] <= params.patrol_radius]
    Guard(id, copy(m.walls), zone, rng, params, GuardBeliefs(), false, start, WAIT,
          :none, start, Pos[], 0, start, false, 0, Message[])
end

mind_changes(g::Guard) = g.mind_changes
take_messages!(g::Guard) = (msgs = g.outbox; g.outbox = Message[]; msgs)
describe(g::Guard) = "G$(g.id) $(g.kind)->$(Tuple(g.target))"

function revise!(g::Guard, p::Percept)
    update_beliefs!(g.beliefs, p)
    g.blocked = g.last_action != WAIT && p.pos == g.last_pos
end

# Where the intruder probably is: `steps` free cells ahead of its sighting.
function predict(walls::BitMatrix, s::Sighting, steps::Int)
    s.facing === nothing && return s.pos         # reported sightingl, no direction to follow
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
    if s !== nothing && age <= g.params.pursue_memory
        push!(ds, Desire(:pursue, predict(g.walls, s, age), 3.0))
    end
    if g.kind == :investigate && p.pos != g.target && p.t - g.since < g.params.investigate_timeout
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
        best.kind != g.kind && g.kind != :none && (g.mind_changes += 1)   # mode switch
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

# Only what I perceive now and never forwarded
function report!(g::Guard, p::Percept)
    for s in p.seen
        s.id == INTRUDER_ID && push!(g.outbox, Message(g.id, :all, :intruder_detected, s.pos, p.t))
    end
    p.alarm !== nothing && g.beliefs.alarm === nothing &&
        push!(g.outbox, Message(g.id, :all, :sensor_alert, p.alarm, p.t))
end

# Reactive: a guard deliberates every turn (no commitment strategy).
function decide!(g::Guard, p::Percept)
    g.params.communicate && report!(g, p)        # here the alarm is reported only if it is news, better that way
    revise!(g, p)
    deliberate!(g, p)
    execute!(g, p)
end

# ------------------------------------------------------------------------------
# Intruder: knows map, objective and exit; plans on its believed danger
# ------------------------------------------------------------------------------
# Capabilities and constants in one place, so I can experiment without going crazy with the code :D
Base.@kwdef struct IntruderParams
    commitment::Symbol        = :blind   # :blind | :open_minded
    uses_danger::Bool         = true     # false: unit-cost plans, no evade
    can_evade::Bool           = true     # false: no :evade desire
    danger_decay::Float64     = 0.7      # danger kept per turn
    danger_weight::Float64    = 10.0     # cell cost = 1 + weight * danger
    evade_weight::Float64     = 2.0      # evade utility = weight * danger here
    evade_radius::Int         = 3        # hiding cells within this many steps
    hide_memory::Int          = 3        # hide from guards seen at most this many turns ago
    hysteresis::Float64       = 0.5      # open-minded: utility gain needed to switch desire
    path_hysteresis::Float64  = 0.25     # open-minded: switch route only if this much cheaper (fraction)
    min_lifetime::Int         = 3        # open-minded: turns before news can reconsider
    # assumed guard model (agents cannot read Params): keep equal to the real values
    believed_guard_depth::Int   = 3      # cone depth marked as dangerous
    believed_capture_range::Int = 1      # danger reach = one guard move + this
end

const COMMITMENTS = (:blind, :open_minded)

mutable struct Intruder <: Agent
    id::Int
    map::GridMap
    params::IntruderParams
    planner_calls::Int
    mind_changes::Int         # intentions dropped before they were achieved
    # --- beliefs ---
    beliefs::IntruderBeliefs
    has_objective::Bool
    # --- intention ---
    kind::Symbol              # :none | :objective | :escape | :evade
    target::Pos
    plan::Vector{Pos}
    utility::Float64          # utility of the intention when adopted (hysteresis)
    since::Int                # turn it was last adopted or confirmed (minimum lifetime)
end

function Intruder(m::GridMap; params::IntruderParams = IntruderParams())
    params.commitment in COMMITMENTS ||
        throw(ArgumentError("unknown commitment :$(params.commitment), use one of $COMMITMENTS"))
    Intruder(INTRUDER_ID, m, params, 0, 0, IntruderBeliefs(), false, :none, m.entrance, Pos[], 0.0, 0)
end

planner_calls(a::Intruder) = a.planner_calls
mind_changes(a::Intruder) = a.mind_changes
describe(a::Intruder) = "I $(a.params.commitment) $(a.kind)->$(Tuple(a.target))"

# Danger as the intruder uses it (all zero without the capability)
danger(a::Intruder) = a.params.uses_danger ? a.beliefs.danger : zeros(size(a.beliefs.danger))
cost_map(a::Intruder) = 1 .+ a.params.danger_weight .* danger(a)

# Every A* call of the intruder goes through here (planner-call metric ofc)
function plan_to(a::Intruder, from::Pos, to::Pos)
    a.planner_calls += 1
    something(astar(a.map.walls, from, to; cost = cost_map(a)), Pos[])
end

function revise!(a::Intruder, p::Percept)
    update_beliefs!(a.beliefs, p)
    P = a.params
    update_danger!(a.beliefs, a.map, p, P.danger_decay, 1 + P.believed_capture_range, P.believed_guard_depth)
    p.pos == a.map.objective && (a.has_objective = true)
    while !isempty(a.plan) && a.plan[1] == p.pos       # plan[1] = next cell
        popfirst!(a.plan)
    end
end

invalid(a::Intruder, p::Percept) = isempty(a.plan) || any(s -> s.pos == a.plan[1], p.seen)

# Commitment strategies: when to think again basically
function reconsider(a::Intruder, p::Percept)
    # no intention or intention achieved: think
    (a.kind == :none || p.pos == a.target) && return true
    # blind: never think mid-route
    a.params.commitment == :blind && return false
    # open-minded: a guard on the next cell, think now
    invalid(a, p) && return true
    # open-minded: news (a guard seen), but not before a minimum lifetime
    p.t - a.since >= a.params.min_lifetime && !isempty(p.seen)
end

# Hiding cell near me: out of sight of recent guards first, then safe, then near, inspired by my beloved MGS game
function evade_target(a::Intruder, p::Percept)
    dist   = bfs_distances(a.map.walls, p.pos)
    guards = [s.pos for s in values(a.beliefs.guards) if a.beliefs.t - s.t <= a.params.hide_memory]
    best, best_score = nothing, Inf
    for q in CartesianIndices(dist)
        0 < dist[q] <= a.params.evade_radius || continue
        seen  = any(g -> line_of_sight(a.map, g, q), guards)
        score = 10 * seen + 5 * danger(a)[q] + dist[q]       # 10 > 5 + radius: hidden wins
        if score < best_score
            best, best_score = q, score
        end
    end
    best
end

function intruder_desires(a::Intruder, p::Percept)
    goal = a.has_objective ? Desire(:escape, a.map.entrance, 1.0) :
                             Desire(:objective, a.map.objective, 1.0)
    ds = [goal]
    u = a.params.evade_weight * danger(a)[p.pos]             # grows with danger here
    if a.params.can_evade && u > 0
        q = evade_target(a, p)
        q === nothing || push!(ds, Desire(:evade, q, u))
    end
    ds
end

function deliberate!(a::Intruder, p::Percept)
    desires = intruder_desires(a, p)
    best = desires[argmax(map(d -> d.utility, desires))]
    plan = plan_to(a, p.pos, best.target)
    # open-minded keeps its intention unless the new one is clearly better
    if a.params.commitment == :open_minded && a.kind != :none && p.pos != a.target && !invalid(a, p)
        cost = cost_map(a)
        if best.kind != a.kind
            keep = best.utility <= a.utility + a.params.hysteresis
        else
            keep = path_cost(cost, plan) >= (1 - a.params.path_hysteresis) * path_cost(cost, a.plan)
        end
        if keep
            a.since = p.t                                    # confirmed: wait before rethinking
            return
        end
    end
    a.kind != :none && p.pos != a.target && (a.mind_changes += 1)        # dropped unfinished
    a.kind, a.target, a.utility, a.plan, a.since = best.kind, best.target, best.utility, plan, p.t
end

execute!(a::Intruder, p::Percept) = follow_plan!(a.plan, p.pos)

function decide!(a::Intruder, p::Percept)
    revise!(a, p)
    reconsider(a, p) && deliberate!(a, p)
    execute!(a, p)
end

# ------------------------------------------------------------------------------
# make_agents for run_episode: intruder + one guard per start cell
# ------------------------------------------------------------------------------
bdi_agents(m::GridMap, rng::AbstractRNG; intruder::IntruderParams = IntruderParams(),
           guard::GuardParams = GuardParams()) =
    Agent[Intruder(m; params = intruder); [Guard(i, m, rng; params = guard) for i in eachindex(m.guard_starts)]]

end # module Agents
