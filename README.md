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
julia --project scripts/run_episode.jl bdi [seed]   # BDI guards + blind intruder (default, seed 1)
julia --project scripts/run_episode.jl escape       # scripted agents
julia --project scripts/run_episode.jl capture
julia --project scripts/run_episode.jl timeout
```
The same seed always gives the same episode.

## Run the experiments
TBD.

## Layout
- `src/` modules: Map, Environment, Perception, Pathfinding, BDI, Communication, Agents,
  Simulation, Experiments
- `test/` automated tests
- `scripts/` entry points to run episodes and experiments
- `results/` experiment outputs (CSV)
