# ==============================================================================
#  Experiments: each one compares named configurations on the same seeds.
#  Results on EVALUATION_SEEDS, calibration on CALIBRATION_SEEDS only. Idea from ML and statistics btw
#
#  Usage (from the repository root):
#      julia --project scripts/experiments.jl                # all four experiments
#      julia --project scripts/experiments.jl <name>         # commitment | ablation | guards | maps | calibration
# ==================================================================================
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Environment
using AdaptiveStealthMAS.Agents, AdaptiveStealthMAS.Experiments

blind = IntruderParams(commitment = :blind)
open_minded(; kw...) = IntruderParams(; commitment = :open_minded, kw...)

const EXPERIMENTS = [
    "commitment" => [Config(name = "blind", intruder = blind),
                     Config(name = "open_minded")],
    "ablation"   => [Config(name = "open_minded"),
                     Config(name = "no evade",  intruder = open_minded(can_evade = false)),
                     Config(name = "no danger", intruder = open_minded(uses_danger = false))],
    "guards"     => [Config(name = "2 guards", map = STRUCTURED_MAP),
                     Config(name = "3 guards", map = STRUCTURED_MAP_3G)],
    "maps"       => [Config(name = "simple, blind",     intruder = blind),
                     Config(name = "simple, open",      ),
                     Config(name = "structured, blind", map = STRUCTURED_MAP, intruder = blind),
                     Config(name = "structured, open",  map = STRUCTURED_MAP)],
]

# Calibration grid on the baseline (2 guards, simple map, open-minded).
# The intruder's believed cone depth follows the real one now
calibration_grid() = [
    Config(name = "depth $d radius $r memory $m timeout $i",
           params   = Params(guard_vision_depth = d),
           intruder = open_minded(believed_guard_depth = d),
           guard    = GuardParams(patrol_radius = r, pursue_memory = m, investigate_timeout = i))
    for d in (2, 3) for r in (3, 4) for m in (1, 2) for i in (5, 10)]

name = isempty(ARGS) ? "all" : ARGS[1]
if name == "calibration"
    run_experiment("calibration", calibration_grid(); seeds = CALIBRATION_SEEDS)
elseif name == "all"
    for (title, configs) in EXPERIMENTS
        run_experiment(title, configs)
        println()
    end
else
    i = findfirst(e -> first(e) == name, EXPERIMENTS)
    i === nothing && error("unknown experiment '$name'; use one of $(first.(EXPERIMENTS)) or calibration")
    run_experiment(name, last(EXPERIMENTS[i]))
end
