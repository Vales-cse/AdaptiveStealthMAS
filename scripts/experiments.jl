# ==============================================================================
#  Experiments: each one compares named configurations on the same seeds.
#  Results on EVALUATION_SEEDS, calibration on CALIBRATION_SEEDS only. Idea from ML and statistics btw
#
#  Usage (from the repository root):
#      julia --project scripts/experiments.jl                # all five experiments
#      julia --project scripts/experiments.jl <name>         # commitment | ablation | guards | maps | communication | calibration
#  CSV (one row per config): results/experiments.csv for all five, else results/<name>.csv
# ==================================================================================
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Environment
using AdaptiveStealthMAS.Agents, AdaptiveStealthMAS.Experiments

const RESULTS = normpath(joinpath(@__DIR__, "..", "results"))   # works from any folder

blind = IntruderParams(commitment = :blind)
open_minded(; kw...) = IntruderParams(; commitment = :open_minded, kw...)

const EXPERIMENTS = [
    "commitment"    => [Config(name = "blind", intruder = blind),
                        Config(name = "open_minded")],
    "ablation"      => [Config(name = "open_minded"),
                        Config(name = "no evade",  intruder = open_minded(can_evade = false)),
                        Config(name = "no danger", intruder = open_minded(uses_danger = false))],
    "guards"        => [Config(name = "2 guards", map = STRUCTURED_MAP),
                        Config(name = "3 guards", map = STRUCTURED_MAP_3G)],
    "maps"          => [Config(name = "simple, blind",     intruder = blind),
                        Config(name = "simple, open",      ),
                        Config(name = "structured, blind", map = STRUCTURED_MAP, intruder = blind),
                        Config(name = "structured, open",  map = STRUCTURED_MAP)],
    "communication" => [Config(name = "$mname, $(c == :blind ? "blind" : "open"), $(comm ? "comm" : "no comm")",
                               map = m, intruder = IntruderParams(commitment = c), guard = GuardParams(communicate = comm))
                        for (mname, m) in ("simple" => SIMPLE_MAP, "structured" => STRUCTURED_MAP,
                                           "structured 3G" => STRUCTURED_MAP_3G)
                        for c in (:blind, :open_minded) for comm in (false, true)],
]

# Calibration, one parameter at a time on the baseline (2 guards, simple map, open-minded).
# Believed values follow the real ones
calibration_grid() = [
    Config(name = "defaults"),
    [Config(name = "patrol_radius $r", guard = GuardParams(patrol_radius = r)) for r in (3, 6)]...,
    [Config(name = "pursue_memory $k", guard = GuardParams(pursue_memory = k)) for k in (1, 3)]...,
    [Config(name = "guard depth $d", params = Params(guard_vision_depth = d),
            intruder = open_minded(believed_guard_depth = d)) for d in (2, 4)]...,
    [Config(name = "max_turns $t", params = Params(max_turns = t)) for t in (45, 80)]...,
    Config(name = "capture_range 0", params = Params(capture_range = 0),
           intruder = open_minded(believed_capture_range = 0)),
]

name = isempty(ARGS) ? "all" : ARGS[1]
rows = []
if name == "calibration"
    grid = calibration_grid()
    append!(rows, csv_rows(name, grid, CALIBRATION_SEEDS, run_experiment(name, grid; seeds = CALIBRATION_SEEDS)))
elseif name == "all"
    for (title, configs) in EXPERIMENTS
        append!(rows, csv_rows(title, configs, EVALUATION_SEEDS, run_experiment(title, configs)))
        println()
    end
else
    i = findfirst(e -> first(e) == name, EXPERIMENTS)
    i === nothing && error("unknown experiment '$name'; use one of $(first.(EXPERIMENTS)) or calibration")
    configs = last(EXPERIMENTS[i])
    append!(rows, csv_rows(name, configs, EVALUATION_SEEDS, run_experiment(name, configs)))
end
write_csv(joinpath(RESULTS, (name == "all" ? "experiments" : name) * ".csv"), rows)
