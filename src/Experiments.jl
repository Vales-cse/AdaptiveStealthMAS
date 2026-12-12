# ==============================================================================
#  Experiments
#  Named configurations run on the same seeds, results printed as a table and written as CSV
#  Calls only run_episode (no experiment logic in the core).
#
#  Depends on: Map, Environment, Agents, Simulation
# ============================================================================
module Experiments

using DelimitedFiles
using ..Map
using ..Environment
using ..Agents
using ..Simulation

export CALIBRATION_SEEDS, EVALUATION_SEEDS, Config, Summary,
       run_config, wilson, summarize, run_experiment, csv_rows, write_csv

const CALIBRATION_SEEDS = 1:600       # tuning only
const EVALUATION_SEEDS  = 1001:1400    # reported results

# One named configuration: everything needed to reproduce it.
Base.@kwdef struct Config
    name::String
    map::GridMap             = SIMPLE_MAP
    params::Params           = Params()
    intruder::IntruderParams = IntruderParams(commitment = :open_minded)
    guard::GuardParams       = GuardParams()
end

# One episode per seed.
function run_config(c::Config, seeds)
    make = (m, rng) -> bdi_agents(m, rng; intruder = c.intruder, guard = c.guard)
    [run_episode(c.map, make; params = c.params, seed) for seed in seeds]
end

# 95% Wilson score interval for k successes out of n (like that it's reliable even for small n or rates near 0%)
function wilson(k::Int, n::Int; z::Float64 = 1.96)
    p = k / n
    center = (p + z^2 / (2n)) / (1 + z^2 / n)
    half   = z / (1 + z^2 / n) * sqrt(p * (1 - p) / n + z^2 / (4n^2))
    (max(0.0, center - half), min(1.0, center + half))
end

struct Summary
    name::String
    episodes::Int
    captured::Int
    escaped::Int
    timeouts::Int
    mean_capture_time::Float64     # captured episodes only (NaN if none)
    mean_path_length::Float64
    mean_planner_calls::Float64       # = intruder replans (one A* call per deliberation)
    mean_mind_changes::Float64        # intruder intentions dropped unfinished
    mean_guard_mode_changes::Float64
    mean_messages::Float64
end

mean(xs) = isempty(xs) ? NaN : sum(xs) / length(xs)

function summarize(name::String, rs::Vector{EpisodeResult})
    count_of(s) = count(r -> r.status == s, rs)
    Summary(name, length(rs), count_of(CAPTURED), count_of(ESCAPED), count_of(TIMEOUT),
            mean([r.capture_time for r in rs if r.capture_time !== nothing]),
            mean([r.intruder_path_length for r in rs]),
            mean([r.planner_calls for r in rs]),
            mean([r.intruder_mind_changes for r in rs]),
            mean([r.guard_mode_changes for r in rs]),
            mean([r.messages for r in rs]))
end

# Map name for the CSV (easy solution ehehe)
const MAP_NAMES = ["SIMPLE_MAP" => SIMPLE_MAP, "STRUCTURED_MAP" => STRUCTURED_MAP,
                   "STRUCTURED_MAP_3G" => STRUCTURED_MAP_3G]
map_name(m::GridMap) = (i = findfirst(x -> last(x) === m, MAP_NAMES); i === nothing ? "custom" : first(MAP_NAMES[i]))

# Only the fields that differ from the defaults
function changes(c::Config)
    diffs = map_name(c.map) == "SIMPLE_MAP" ? String[] : ["map=$(map_name(c.map))"]
    for (prefix, x, d) in (("", c.params, Params()), ("intruder.", c.intruder, IntruderParams()),
                           ("guard.", c.guard, GuardParams()))
        for f in fieldnames(typeof(x))
            getfield(x, f) == getfield(d, f) || push!(diffs, "$prefix$f=$(getfield(x, f))")
        end
    end
    join(diffs, "; ")
end

# Which project milestone a config is (per map); "" for ablations and variants
function role(c::Config)
    c.params == Params() || return ""
    c.intruder == IntruderParams(commitment = :blind) && c.guard == GuardParams() && return "baseline"
    c.intruder == IntruderParams(commitment = :open_minded) || return ""
    c.guard == GuardParams() ? "MVP" : c.guard == GuardParams(communicate = true) ? "final" : ""
end

const CSV_HEADER = ["experiment", "config", "role", "changes_from_defaults", "seeds", "episodes",
                    "captured_pct", "captured_ci95", "escaped_pct", "escaped_ci95", "timeout_pct", "timeout_ci95",
                    "capture_turn", "path_length", "astar_calls", "mind_changes", "guard_mode_changes",
                    "messages", "julia"]

r4(x) = isnan(x) ? "" : round(x; digits = 4)       # more precise than the table, without float noise
ci95(k, n) = ((lo, hi) = wilson(k, n); "$(r4(100lo))-$(r4(100hi))")

# One row per config, same numbers as the terminal table but more precision
csv_rows(title, configs, seeds, summaries) =
    [Any[title, c.name, role(c), changes(c), "$(first(seeds))-$(last(seeds))", s.episodes,
         r4(100s.captured / s.episodes), ci95(s.captured, s.episodes),
         r4(100s.escaped / s.episodes), ci95(s.escaped, s.episodes),
         r4(100s.timeouts / s.episodes), ci95(s.timeouts, s.episodes),
         r4(s.mean_capture_time), r4(s.mean_path_length), r4(s.mean_planner_calls),
         r4(s.mean_mind_changes), r4(s.mean_guard_mode_changes), r4(s.mean_messages), string(VERSION)]
     for (c, s) in zip(configs, summaries)]

write_csv(path, rows) = (mkpath(dirname(path)); writedlm(path, [CSV_HEADER, rows...], ','); println("-> ", path))

pct(x) = lpad(round(100x; digits = 1), 5) * "%"
num(x) = isnan(x) ? "    -" : lpad(round(x; digits = 1), 5)
rate(k, n) = ((lo, hi) = wilson(k, n); "$(pct(k / n)) [$(pct(lo)) $(pct(hi))]")

# Every config on the same seeds; prints one row per config.
function run_experiment(title::String, configs::Vector{Config}; seeds = EVALUATION_SEEDS)
    summaries = [summarize(c.name, run_config(c, seeds)) for c in configs]
    w = maximum(length(c.name) for c in configs) + 2      # name column fits the longest name
    println("== $title, seeds $(first(seeds)):$(last(seeds))")
    println(rpad("config", w), rpad("role", 10), rpad("captured [95% CI]", 24), rpad("escaped [95% CI]", 24),
            rpad("timeout [95% CI]", 24),
            "cap.turn  path replans changes g.modes  msgs")
    for (c, s) in zip(configs, summaries)
        n = s.episodes
        println(rpad(s.name, w), rpad(role(c), 10), rpad(rate(s.captured, n), 24), rpad(rate(s.escaped, n), 24),
                rpad(rate(s.timeouts, n), 24), num(s.mean_capture_time), "  ", num(s.mean_path_length),
                "   ", num(s.mean_planner_calls), "   ", num(s.mean_mind_changes),
                "   ", num(s.mean_guard_mode_changes), " ", num(s.mean_messages))
    end
    summaries
end

end # module Experiments
