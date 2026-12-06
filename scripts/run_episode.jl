# ==============================================================================
#  Demo: one episode on SIMPLE_MAP, shown as an ASCII trace.
#
#  Usage (from the repository root):
#      julia --project scripts/run_episode.jl bdi [seed] [blind|open_minded] [comm]   # BDI agents
#      julia --project scripts/run_episode.jl escape       # scripted agents
#      julia --project scripts/run_episode.jl capture
#      julia --project scripts/run_episode.jl timeout
# ==============================================================================
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Environment
using AdaptiveStealthMAS.Agents, AdaptiveStealthMAS.Simulation

# Scripted scenarios, written BY HAND for the current SIMPLE_MAP (objective
# at (2,9), guards at (3,4) and (6,7)): update them if the map changes.
# Intruder round trip: east along row 10, north along column 10, one step
# west onto the objective, then back the same way.
const ROUND_TRIP = "EEEEEEEEE NNNNNNNN W  E SSSSSSSS WWWWWWWWW"   # 36 moves

const SCENARIOS = Dict(
    "escape"  => (ROUND_TRIP, repeat("WWEE", 9), repeat("WWEE", 9)),   # guards stay away
    "capture" => (ROUND_TRIP, "", "EE"),                                # guard 2 blocks the route
    "timeout" => ("", "", ""),                                          # nobody moves
)

name = isempty(ARGS) ? "bdi" : ARGS[1]
seed = length(ARGS) >= 2 ? parse(Int, ARGS[2]) : 1
commitment = length(ARGS) >= 3 ? Symbol(ARGS[3]) : :blind
communicate = length(ARGS) >= 4 && ARGS[4] == "comm"
if name == "bdi"
    make = (m, rng) -> bdi_agents(m, rng; intruder = IntruderParams(; commitment),
                                  guard = GuardParams(; communicate))
else
    haskey(SCENARIOS, name) ||
        error("unknown scenario '$name'; use bdi or one of $(sort(collect(keys(SCENARIOS))))")
    intruder, g1, g2 = SCENARIOS[name]
    make = (m, rng) -> [ScriptedAgent(0, intruder), ScriptedAgent(1, g1), ScriptedAgent(2, g2)]
end
r = run_episode(SIMPLE_MAP, make; seed, trace = true)

for f in r.trace
    println(f, "\n")
end
println("== scenario '$name' (seed $seed$(name == "bdi" ? ", $commitment$(communicate ? ", comm" : "")" : "")): $(r.status) after $(r.turns) turns",
        " | intruder moved $(r.intruder_path_length) cells",
        " | alarm turn: $(something(r.alarm_turn, "-"))",
        " | capture turn: $(something(r.capture_time, "-"))",
        " | planner calls: $(r.planner_calls)",
        " | messages: $(r.messages)")
