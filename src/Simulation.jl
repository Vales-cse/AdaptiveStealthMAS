# ==============================================================================
#  Simulation
#  The episode loop. This is the ONLY module that touches both sides: it owns
#  the WorldState and the agents, and connects them through Perception.
#
#  One turn:
#     0. messages sent last turn are delivered (inside the Percept)
#     1. every agent (sorted by id) gets its Percept and chooses an action
#     2. the environment resolves all the actions at the same time (step!)
#     3. the turn is recorded (ASCII trace, metrics)
#  until the status is no longer RUNNING (CAPTURED, ESCAPED or TIMEOUT).
#
#  Depends on: Map, Communication, Environment, Perception, Agents
# ==============================================================================
module Simulation

using Random
using ..Map
using ..Communication
using ..Environment
using ..Perception
using ..Agents

export EpisodeResult, run_episode, render, frame

# ------------------------------------------------------------------------------
# Result of one episode (the raw material for the experiment metrics)
# ------------------------------------------------------------------------------
struct EpisodeResult
    status::Status
    turns::Int                          # rounds played
    capture_time::Union{Nothing,Int}    # turn of the capture, if any
    alarm_turn::Union{Nothing,Int}      # turn the objective was taken, if any
    intruder_path_length::Int           # number of cells the intruder actually moved
    messages::Int                       # messages sent by all guards
    planner_calls::Int                  # A* calls of the intruder
    intruder_mind_changes::Int          # intentions the intruder dropped unfinished
    guard_mode_changes::Int             # mode switches, all guards together
    trace::Vector{String}              # one ASCII frame per turn (empty if trace = false)
end

# ------------------------------------------------------------------------------
# run_episode
# ------------------------------------------------------------------------------
# `make_agents(map, rng)` builds the agents of the episode and returns them in
# a vector (any order): the intruder with id 0 and guards 1..n. Agents are
# built INSIDE the episode, like `simular(ctor, semilla)` in the reference
# example, so that they can receive the episode RNG: one seeded RNG per
# episode, passed explicitly, and the same seed gives the same episode.
function run_episode(m::GridMap, make_agents::Function;
                     params::Params = Params(), seed::Integer = 1, trace::Bool = false)
    rng   = Xoshiro(seed)
    world = new_world(m, params)
    agents = sort(collect(make_agents(m, rng)); by = agent_id)   # sorted iteration: 0, 1, 2...
    map(agent_id, agents) == agent_ids(world) ||
        throw(ArgumentError("agents must have ids $(agent_ids(world)), got $(map(agent_id, agents))"))

    frames = String[]
    trace && push!(frames, frame(world))
    path_length = 0
    net = Network()
    while world.status == RUNNING
        # 1. everybody decides on its own percept; messages sent last turn arrive now
        delivered = deliverable!(net, world.t)
        sent = Message[]
        actions = Dict{Int,Action}()
        for a in agents
            actions[agent_id(a)] = decide!(a, perceive(world, agent_id(a); inbox = addressed_to(delivered, agent_id(a))))
            append!(sent, take_messages!(a))
        end
        foreach(m -> send!(net, m), sent)
        # 2. simultaneous resolution
        before = world.intruder.pos
        events = step!(world, actions)
        # 3. bookkeeping
        world.intruder.pos != before && (path_length += 1)
        trace && push!(frames, frame(world, events; minds = filter(!isempty, describe.(agents)), sent))
    end

    capture_time = world.status == CAPTURED ? world.t : nothing
    alarm_turn   = isempty(world.alarms) ? nothing : first(world.alarms[1])
    calls = sum(planner_calls, agents)                 # only the intruder counts (see DECISIONS)
    guards = agents[2:end]                             # sorted: agents[1] is the intruder
    EpisodeResult(world.status, world.t, capture_time, alarm_turn, path_length, length(net.log), calls,
                  mind_changes(agents[1]), sum(mind_changes, guards; init = 0), frames)
end

# ------------------------------------------------------------------------------
# ASCII visualisation
# ------------------------------------------------------------------------------
#   #  wall    .  floor    E  entrance/exit    O  objective (o once taken)
#   I  intruder    1..9  guards    X  guard and intruder on the same cell
#   ?  floor seen by a guard    !  floor seen by the intruder (guard wins on overlap)
const ARROW = Dict(N => '^', E => '>', S => 'v', W => '<')

# The grid only: GRID_SIZE lines of GRID_SIZE space-separated characters.
function render(w::WorldState)
    m = w.map
    grid = fill('.', size(m.walls))
    grid[m.walls] .= '#'
    grid[m.entrance]  = 'E'
    grid[m.objective] = w.has_objective ? 'o' : 'O'
    # cones on floor only; the intruder (id 0) goes first, so guard cones win
    for id in agent_ids(w), q in perceive(w, id).visible
        grid[q] in ('.', '!') && (grid[q] = id == INTRUDER_ID ? '!' : '?')
    end
    grid[w.intruder.pos] = 'I'
    for g in w.guards
        grid[g.pos] = g.pos == w.intruder.pos ? 'X' : Char('0' + g.id)
    end
    # a space between columns makes cells look square in a terminal
    join([join(grid[r, :], ' ') for r in axes(grid, 1)], "\n")
end

# One frame: header + grid + facings (+ events and agent intentions of the turn).
function frame(w::WorldState, ev::Union{Nothing,StepEvents} = nothing; minds::Vector{String} = String[],
               sent::Vector{Message} = Message[])
    header = "t=$(w.t)  status=$(w.status)  objective=$(w.has_objective ? "taken" : "no")"
    who(a) = (a.id == INTRUDER_ID ? "I" : "G$(a.id)") * "$(Tuple(a.pos))$(ARROW[a.facing])"
    facings = join([who(w.intruder); who.(w.guards)], "  ")
    notes = String[]
    if ev !== nothing
        ev.alarm === nothing || push!(notes, "ALARM at $(Tuple(ev.alarm))")
        isempty(ev.captured_by) || push!(notes, "captured by guard(s) $(ev.captured_by)")
        isempty(ev.blocked) || push!(notes, "blocked: $(ev.blocked)")
    end
    isempty(minds) || push!(notes, join(minds, "  |  "))     # what each agent intends
    isempty(sent) || push!(notes, "sent: " * join(["G$(m.sender) $(m.type) $(Tuple(m.pos))" for m in sent], "  "))
    join([header; render(w); facings; notes], "\n")
end

end # module Simulation
