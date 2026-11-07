# ==============================================================================
#  Demo: one episode on SIMPLE_MAP with SCRIPTED agents, shown as an ASCII trace.
#
#  Usage (from the repository root):
#      julia --project scripts/run_episode.jl            # escape scenario
#      julia --project scripts/run_episode.jl capture
#      julia --project scripts/run_episode.jl timeout
# ==============================================================================
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Environment
using AdaptiveStealthMAS.Agents, AdaptiveStealthMAS.Simulation

# The scripts below are written BY HAND for the current SIMPLE_MAP (objective
# at (2,9), guards at (3,6) and (6,8)). If you change the map, update them too:
# a route that walks into a wall just wastes turns (blocked move = WAIT).
# From Stage 4 on, the intruder plans its own route with A* and this goes away.
#
# Intruder round trip: east along row 10, north along column 10 up to (2,10),
# one step west onto the objective, then back the same way to the entrance.
const ROUND_TRIP = "EEEEEEEEE NNNNNNNN W  E SSSSSSSS WWWWWWWWW"   # 36 moves

const SCENARIOS = Dict(
    # guards walk back and forth (2 cells west, 2 east), never close to column 10
    "escape"  => (ROUND_TRIP, repeat("WWEE", 9), repeat("WWEE", 9)),
    # guard 2 steps onto the intruder's route and waits there
    "capture" => (ROUND_TRIP, "", "EE"),
    # nobody moves
    "timeout" => ("", "", ""),
)

name = isempty(ARGS) ? "escape" : ARGS[1]
haskey(SCENARIOS, name) || error("unknown scenario '$name'; use one of $(sort(collect(keys(SCENARIOS))))")
intruder, g1, g2 = SCENARIOS[name]

make = (m, rng) -> [ScriptedAgent(0, intruder), ScriptedAgent(1, g1), ScriptedAgent(2, g2)]
r = run_episode(SIMPLE_MAP, make; seed = 1, trace = true)

for f in r.trace
    println(f, "\n")
end
println("== scenario '$name': $(r.status) after $(r.turns) turns",
        " | intruder moved $(r.intruder_path_length) cells",
        " | alarm turn: $(something(r.alarm_turn, "-"))",
        " | capture turn: $(something(r.capture_time, "-"))")
