# ==============================================================================
#  Perception
#  What an agent PERCEIVES (it never sees the whole world). This is the ONLY
#  bridge from the world to the agents: the simulator calls `perceive` and
#  hands the resulting Percept to the agent; the agent never gets WorldState.
#
#  Stage 1: the percept only contains the agent's own state (scripted agents
#  ignore it anyway). Stage 2 adds the vision cone: visible agents, walls...
#
#  Depends on: Map, Environment
# ==============================================================================
module Perception

using ..Map
using ..Environment

export Percept, perceive

struct Percept
    t::Int              # current turn (number of rounds already played)
    id::Int             # who is perceiving (0 = intruder, 1..n = guards)
    pos::Pos            # own position
    facing::Dir         # own facing
end

# The percept of agent `id` in world `w`. Only data copied out of the world
# goes into the Percept (Pos and Dir are immutable values, not references).
function perceive(w::WorldState, id::Int)
    a = agent_state(w, id)
    Percept(w.t, id, a.pos, a.facing)
end

end # module Perception
