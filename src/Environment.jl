# ==============================================================================
#  Environment
#  The DYNAMIC part of the world (ground truth). Only the simulator may read or
#  modify a WorldState; agents never see it (they receive a Percept, built in
#  Perception.jl).
#
#  Turn rule: every agent chooses an action first, then `step!` resolves ALL
#  of them at the same time, using the positions at the start of the turn.
#  Order of resolution inside step!:
#     1. wanted cell of each agent (a move into a wall/border = WAIT)
#     2. guard-guard conflicts (lowest id wins, no swaps, no entering a cell
#        held by a guard that stays)
#     3. apply moves and facings
#     4. capture   (Manhattan distance <= capture_range, or swapped cells)
#     5. objective (first entry sets has_objective and fires ONE alarm)
#     6. escape    (back on the entrance after the objective)
#     7. terminal status: CAPTURED > ESCAPED > TIMEOUT
#
#  Depends on: Map
# ==============================================================================
module Environment

using ..Map

export Params, AgentState, WorldState, Status, RUNNING, CAPTURED, ESCAPED, TIMEOUT,
       StepEvents, new_world, step!, agent_state, agent_ids

# ------------------------------------------------------------------------------
# Parameters of an episode (values to be calibrated, see DECISIONS)
# ------------------------------------------------------------------------------
Base.@kwdef struct Params
    capture_range::Int         = 1    # guard captures at Manhattan distance <= this
    max_turns::Int             = 60   # number of rounds of actions before TIMEOUT
    guard_vision_depth::Int    = 3    # depth of the vision cone
    intruder_vision_depth::Int = 3    # depth of the vision cone
end

# ------------------------------------------------------------------------------
# State of the world
# ------------------------------------------------------------------------------
# INTRUDER_ID (= 0) is defined in Map: guards are 1..n.

mutable struct AgentState
    id::Int
    pos::Pos
    facing::Dir           # direction of the last SUCCESSFUL move; WAIT/blocked keep it
end

@enum Status RUNNING CAPTURED ESCAPED TIMEOUT

mutable struct WorldState
    map::GridMap                      # static part (walls, objective, entrance)
    params::Params
    t::Int                            # rounds of actions already resolved (starts at 0)
    intruder::AgentState
    guards::Vector{AgentState}        # guards[i].id == i
    has_objective::Bool               # intruder has reached the objective
    alarms::Vector{Tuple{Int,Pos}}    # (turn, cell) of every alarm fired (at most one)
    status::Status
end

# What happened during one call to step! (used by the simulator for the trace).
# The alarm sends no message by itself... in a map this small it would hand every guard the intruder's
# position, so guards learn it only by seeing it, more easy
struct StepEvents
    blocked::Vector{Int}              # ids of agents whose move was cancelled
    captured_by::Vector{Int}          # ids of guards that captured the intruder
    alarm::Union{Nothing,Pos}         # cell of the alarm fired this turn, if any
end

# Initial state: everybody on its start cell with its initial facing.
function new_world(m::GridMap, params::Params = Params())
    intruder = AgentState(INTRUDER_ID, m.entrance, m.intruder_facing)
    guards = [AgentState(i, m.guard_starts[i], m.guard_facings[i]) for i in eachindex(m.guard_starts)]
    WorldState(m, params, 0, intruder, guards, false, Tuple{Int,Pos}[], RUNNING)
end

agent_ids(w::WorldState) = [INTRUDER_ID; [g.id for g in w.guards]]   # sorted: 0, 1, 2, ...
agent_state(w::WorldState, id::Int) = id == INTRUDER_ID ? w.intruder : w.guards[id]

# ------------------------------------------------------------------------------
# Step 1: the cell an agent WANTS to enter (walls and border stop it)
# ------------------------------------------------------------------------------
function wanted_cell(m::GridMap, a::AgentState, action::Action)
    d = dir_of(action)
    d === nothing && return a.pos               # WAIT
    q = a.pos + delta(d)
    is_free(m, q) ? q : a.pos                   # blocked move = stay (same as WAIT)
end

# ------------------------------------------------------------------------------
# Step 2: guard-guard conflicts
# ------------------------------------------------------------------------------
# `old[i]` is where guard i is, `want[i]` where it wants to go. A guard that
# cannot move simply stays. Cancelling one move can invalidate another (a guard
# that wanted to follow it), so the checks are repeated until nothing changes.
# Every change sends a guard back to its old cell, so the loop always ends.
function resolve_guards(old::Vector{Pos}, want::Vector{Pos})
    final = copy(want)
    changed = true
    while changed
        changed = false
        for i in eachindex(final)
            final[i] == old[i] && continue                 # not moving: nothing to check
            for j in eachindex(final)
                j == i && continue
                same_target = final[j] == final[i] &&
                              (final[j] == old[j] || j < i) # j stays there, or j has priority
                swap = final[j] == old[i] && old[j] == final[i]
                if same_target || swap
                    final[i] = old[i]
                    changed = true
                    break
                end
            end
        end
    end
    final
end

# ------------------------------------------------------------------------------
# Steps 3-7: resolve one turn
# ------------------------------------------------------------------------------
# `actions` maps agent id -> Action. A missing id means WAIT.
function step!(w::WorldState, actions::Dict{Int,Action})
    w.status == RUNNING || throw(ArgumentError("the episode has already finished ($(w.status))"))
    act(id) = get(actions, id, WAIT)
    m, P = w.map, w.params

    # 1. wanted cells, computed from the positions at the START of the turn
    old_i = w.intruder.pos
    old_g = [g.pos for g in w.guards]
    want_i = wanted_cell(m, w.intruder, act(INTRUDER_ID))
    want_g = [wanted_cell(m, g, act(g.id)) for g in w.guards]

    # 2. guard conflicts (the intruder never blocks a guard: meeting it = capture)
    final_g = resolve_guards(old_g, want_g)

    # 3. apply moves. Facing changes only if the agent really moved.
    blocked = Int[]
    apply!(a, new, action) =
        if new != a.pos
            a.facing = dir_of(action)
            a.pos = new
        elseif action != WAIT
            push!(blocked, a.id)                 # wanted to move but could not
        end
    apply!(w.intruder, want_i, act(INTRUDER_ID))
    for (i, g) in enumerate(w.guards)
        apply!(g, final_g[i], act(g.id))
    end
    w.t += 1                                     # this round of actions is done

    # 4. capture: close enough after moving, or swapped cells (they "crossed"
    #    each other; with capture_range >= 1 this is already covered by the
    #    distance, but it keeps capture_range = 0 consistent)
    captured_by = Int[]
    for (i, g) in enumerate(w.guards)
        close   = manhattan(g.pos, w.intruder.pos) <= P.capture_range
        crossed = g.pos == old_i && old_g[i] == w.intruder.pos
        (close || crossed) && push!(captured_by, g.id)
    end

    # 5. objective: only the FIRST entry counts and fires the single alarm
    alarm = nothing
    if !w.has_objective && w.intruder.pos == m.objective
        w.has_objective = true
        alarm = m.objective
        push!(w.alarms, (w.t, alarm))
    end

    # 6. escape: back on the entrance, but only once the objective is taken
    escaped = w.has_objective && w.intruder.pos == m.entrance

    # 7. terminal status, with priority CAPTURED > ESCAPED > TIMEOUT
    w.status = !isempty(captured_by) ? CAPTURED :
               escaped               ? ESCAPED  :
               w.t >= P.max_turns    ? TIMEOUT  : RUNNING

    StepEvents(blocked, captured_by, alarm)
end

end # module Environment
