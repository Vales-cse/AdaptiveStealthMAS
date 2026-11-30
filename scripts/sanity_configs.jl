# ============================================================================
#  Sanity check (not the final experiments, just to help me): a few seeded episodes per intruder
#  configuration on SIMPLE_MAP, outcome counts and mean A* calls.
#  To compare a new variant, add one line to CONFIGS.

#  Usage (from the repository root):
#      julia --project scripts/sanity_configs.jl [episodes]   # default 100
# ==============================================================================
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Environment
using AdaptiveStealthMAS.Agents, AdaptiveStealthMAS.Simulation

# NOTE: for now evade HURTS the intruder: with 200 seeds "open, no evade" escapes 51 times
# vs 43 for "open" (stepping aside costs turns while guards close in)... so calibrate
# evade_weight / evade_radius in Stage 6.
const CONFIGS = [
    "blind"            => IntruderParams(commitment = :blind),
    "open"             => IntruderParams(commitment = :open_minded),
    "open, no evade"   => IntruderParams(commitment = :open_minded, can_evade = false),
]

episodes = isempty(ARGS) ? 100 : parse(Int, ARGS[1])
println("SIMPLE_MAP, seeds 1:$episodes (same seeds for every configuration)")
for (name, intruder) in CONFIGS
    make = (m, rng) -> bdi_agents(m, rng; intruder)
    results = [run_episode(SIMPLE_MAP, make; seed) for seed in 1:episodes]
    count_of(s) = count(r -> r.status == s, results)
    calls = sum(r -> r.planner_calls, results) / episodes
    println(rpad(name, 18), " captured $(count_of(CAPTURED))  escaped $(count_of(ESCAPED))",
            "  timeout $(count_of(TIMEOUT))  mean A* calls $(round(calls; digits = 2))")
end
