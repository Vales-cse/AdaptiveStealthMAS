# ==============================================================================
#  Agents
#  Agent interface (as in the reference example):
#
#      abstract type Agent end
#      decide!(agent, percept) -> Action     one method per agent type
#
#  `decide!` receives ONLY a Percept; it may update the agent's own memory
#  (hence the `!`) and returns the action for this turn. Multiple dispatch
#  picks the right behaviour for each kind of agent.
#
#  Stage 1: only ScriptedAgent, which plays a fixed list of actions and is used
#  to test the environment and the simulation loop. Guards and the intruder
#  (BDI) come in Stage 3.
#
#  Depends on: Map, Perception (Pathfinding, BDI, Communication from Stage 3/5)
# ==============================================================================
module Agents

using ..Map
using ..Perception

export Agent, decide!, agent_id, ScriptedAgent, parse_script

abstract type Agent end

# Every concrete agent must have a field `id` (0 = intruder, 1..n = guards)
# and a method decide!(a, p::Percept)::Action.
agent_id(a::Agent) = a.id
function decide! end

# ------------------------------------------------------------------------------
# Scripted agent: plays its script one action per turn, then WAITs forever.
# It ignores the percept on purpose: it is a "puppet" for tests and demos.
# ------------------------------------------------------------------------------
mutable struct ScriptedAgent <: Agent
    id::Int
    script::Vector{Action}
    next::Int                 # index of the next action to play
end
ScriptedAgent(id::Int, script::Vector{Action}) = ScriptedAgent(id, script, 1)
ScriptedAgent(id::Int, script::AbstractString) = ScriptedAgent(id, parse_script(script))

function decide!(a::ScriptedAgent, ::Percept)
    a.next > length(a.script) && return WAIT
    action = a.script[a.next]
    a.next += 1
    action
end

# Compact script notation: one character per turn.
#   N E S W = move in that direction, . = WAIT. Spaces are ignored, so long
#   scripts can be grouped for readability: "EEEEE EEEE NNNN".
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

end # module Agents
