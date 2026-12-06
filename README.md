# AdaptiveStealthMAS

Turn-based multi-agent system in Julia: an intruder must reach an objective and escape through an
exit on a 10x10 grid while guards patrol, investigate, pursue and capture. All agents are BDI agents
built from scratch (Julia standard library only, no agent frameworks), acting only on private
beliefs built from a partial, wall-blocked vision cone.

> Work in progress. Reproduction steps will be completed in Stage 7.

## Requirements
- Julia >= 1.10 (developed with 1.13)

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
The same seed always gives the same episode. With `comm` the guards share what they see; the trace
shows the messages sent each turn (`sent: G1 intruder_detected (4, 2)`).

## Run the experiments
Each experiment runs every configuration on the same seeds and prints a table: capture / escape /
timeout rates with a 95% Wilson interval, then means per episode:
- `cap.turn`: turn of the capture (captured episodes only); `path`: cells moved by the intruder
- `replans`: intruder deliberations (each one is one A* call of course)
- `changes`: intruder intentions dropped before being achieved (always 0 for the blind intruder)
- `g.modes`: guard mode switches (patrol / investigate / pursue), all guards together to keep it simple
- `msgs`: messages sent by the guards (0 unless communication is on)
```
julia --project scripts/experiments.jl                 # all five experiments
julia --project scripts/experiments.jl commitment      # blind vs open-minded intruder
julia --project scripts/experiments.jl ablation        # intruder without evade / without danger map
julia --project scripts/experiments.jl guards          # 2 vs 3 guards (structured map)
julia --project scripts/experiments.jl maps            # simple vs structured map
julia --project scripts/experiments.jl communication   # guards without vs with communication (3 maps, both intruders)
julia --project scripts/experiments.jl calibration     # one parameter at a time, on the calibration seeds
```
Results are reported on seeds 1001-1400; parameters were calibrated on seeds 1-600 only, so the
reported numbers are not tuned on the same episodes. 
Remember that results are deterministic, so the same command always prints the same table.

`calibration` shows how the setup was chosen, it only changes one parameter at a time on seeds 1-600.
The parameters barely changed the outcome, so they kept their defaults and only the guards'
starting cells were moved away from the objective.

## Layout
- `src/` modules: Map, Environment, Perception, Pathfinding, BDI, Communication, Agents,
  Simulation, Experiments
- `test/` automated tests
- `scripts/` entry points to run episodes and experiments
- `results/` experiment outputs (CSV)
