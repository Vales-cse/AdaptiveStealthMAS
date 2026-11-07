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
Demo with scripted agents on the simple map, printed as an ASCII trace:
```
julia --project scripts/run_episode.jl            # escape scenario
julia --project scripts/run_episode.jl capture
julia --project scripts/run_episode.jl timeout
```

## Run the experiments
TBD.

## Layout
- `src/` modules: Map, Environment, Perception, Pathfinding, BDI, Communication, Agents,
  Simulation, Experiments
- `test/` automated tests
- `scripts/` entry points to run episodes and experiments
- `results/` experiment outputs (CSV)
