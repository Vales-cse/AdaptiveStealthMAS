# AdaptiveStealthMAS

Turn-based multi-agent system in Julia. 
Basically an intruder must reach an objective and escape through an exit on a 10x10 grid while guards patrol, investigate, pursue and capture. 
All agents are BDI agents built from scratch, acting only on private beliefs built from a partial, wall-blocked vision cone (MGS2 style).

## Requirements
- Julia >= 1.10 (developed initially with 1.13, then the reported results were produced with Julia 1.13.4)
- No external packages, so you only need the standard library (Random, DelimitedFiles, and Test for the tests)

Results are deterministic, this way the same seeds and the same Julia version always give the same numbers!
Another Julia version runs the same code, but its random number sampling may differ, so the numbers can change slightly, this is why every CSV row records the Julia version.

## Setup
Nothing to install! The scripts run with the standard library that comes with Julia (all commands below are run from the repository root). The first `Pkg.test()` needs internet once so that Pkg downloads its package registry and a registered copy of DelimitedFiles, an upgradable standard library. (You're welcome!)

## Run the tests
```
julia --project -e 'using Pkg; Pkg.test()'
```

## Run an episode
One episode on the simple map, printed as an ASCII trace (grid, vision cones, each agent's intention):
```
julia --project scripts/run_episode.jl bdi [seed] [blind|open_minded] [comm]   # BDI agents (default: seed 1, blind, no comm)
julia --project scripts/run_episode.jl escape       # scripted agents
julia --project scripts/run_episode.jl capture
julia --project scripts/run_episode.jl timeout
```
The same seed always gives the same episode. With `comm` the guards share what they see, the trace shows the messages sent each turn (`sent: G1 intruder_detected (4, 2)`).

## Run the experiments
Each experiment runs every configuration on the same seeds and prints a table: capture / escape /
timeout rates with a 95% Wilson interval, then means per episode:
- `cap.turn`: turn of the capture (captured episodes only); `path`: cells moved by the intruder
- `replans`: intruder deliberations (each one is one A* call of course)
- `changes`: intruder intentions dropped before being achieved (always 0 for the blind intruder of course)
- `g.modes`: guard mode switches (patrol / investigate / pursue), all guards together to keep it simple
- `msgs`: messages sent by the guards (0 unless communication is on)

| Command | Compares | Seeds | Output file |
|---|---|---|---|
| `julia --project scripts/experiments.jl` | all five experiments below | 1001-1400 | `results/experiments.csv` |
| `julia --project scripts/experiments.jl commitment` | blind vs open-minded intruder | 1001-1400 | `results/commitment.csv` |
| `julia --project scripts/experiments.jl ablation` | intruder without evade / without danger map | 1001-1400 | `results/ablation.csv` |
| `julia --project scripts/experiments.jl guards` | 2 vs 3 guards (structured map) | 1001-1400 | `results/guards.csv` |
| `julia --project scripts/experiments.jl maps` | simple vs structured map | 1001-1400 | `results/maps.csv` |
| `julia --project scripts/experiments.jl communication` | guards without vs with communication (3 maps, both intruders) | 1001-1400 | `results/communication.csv` |
| `julia --project scripts/experiments.jl calibration` | one parameter at a time | 1-600 | `results/calibration.csv` |

Results are reported on seeds 1001-1400 while parameters were calibrated on seeds 1-600 only, so the reported numbers are not tuned on the same episodes, an idea that I took from ML and DL.
Remember that results are deterministic, so the same command always prints the same table, it was intentional.

`calibration` shows how the setup was chosen, it only changes one parameter at a time on seeds 1-600.
```
julia --project scripts/experiments.jl calibration     # writes results/calibration.csv
```

The `role` column marks the milestones of the project, on each map:
- `baseline`: blind intruder (plans its route once and never reacts), guards without communication
- `MVP`: open-minded intruder (danger map, hides from guards, replans on news), guards without communication
- `final`: MVP + guards that share what they see (spoiler: it helps the intruder rather than the guards)

The CSV has one row per configuration with the same numbers as the table, at 4 decimals precision, plus `changes_from_defaults` (the parameters that differ from the defaults in `src/`, so the row can be rerun) and `julia` (the version used, important to replicate results). `results/` holds the reported results.

## Layout
- `src/` modules (in load order): Map, Communication, Environment, Perception, Pathfinding, BDI, Agents, Simulation, Experiments
- `test/` automated tests (`runtests.jl` includes one file per area)
- `scripts/` entry points to run episodes and experiments
- `results/` experiment outputs (CSV)
- `Project.toml` project file (standard library dependencies only)

## Modules
Each module depends only on modules loaded before it.
- **Map**: the static world composed of walls, objective, entrance/exit and guard starts, written as a plan of characters and checked by `parse_map`. Also positions, directions, actions and the three project maps.
- **Communication**: messages between guards (`:intruder_detected` `:sensor_alert`) and the `Network` that delivers them one turn after they are sent, with no losses. Logically, the intruder is not on the network!
- **Environment**: the ground truth (`WorldState`) and `step!`, which resolves the actions of all agents at the same time like guard conflicts, moves, capture, objective and alarm, escape, end of episode. Agents never see it.
- **Perception**: the only bridge from the world to the agents. `perceive` builds the `Percept` (vision cone blocked by walls, agents seen, visible alarm, delivered messages), other than that agents get nothing else.
- **Pathfinding**: deterministic A* with an optional cost per cell (used for danger aware routes) and BFS distances.
- **BDI**: beliefs updated only from percepts (last sighting of each agent, alarm, the intruder's danger map), desires (kind, target, utility) and plan following.
- **Agents**: the guards (patrol, investigate, pursue, chosen by utility every turn) and the intruder (objective, escape, evade, with the blind or open-minded commitment strategy). Each one runs revise -> reconsider -> deliberate -> execute inside `decide!(agent, percept)` like we have seen on class!
- **Simulation**: the episode loop, the only module that touches both sides, here it delivers messages, gives each agent its percept, collects the actions, calls `step!` and records metrics and the ASCII trace.
- **Experiments**: named configurations run on the same seeds with `run_episode` only, Wilson intervals, the terminal tables and the CSV output.

## License

MIT License

## Author

[Valerio Ascione] (https://github.com/Vales-cse)

---

*This project was developed as part of the course Síntesis, Verificación y Razonamiento de Agentes Inteligentes, held by professor Fernando Sancho Caparrini.*