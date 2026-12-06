# ==============================================================================
#  Test suite. Run with:  julia --project -e 'using Pkg; Pkg.test()'
#  (always a fresh Julia process, so it never sees stale REPL definitions)
#
#  Philosophy: few tests, each one checking a RULE of the system (from
#  DECISIONS), not a particular layout. Maps are built inside each test with
#  `make_map`, so editing the project maps never breaks a test, and every test
#  stays valid when smarter agents are added.
# ==============================================================================
using Test, Random
using AdaptiveStealthMAS
using AdaptiveStealthMAS.Map, AdaptiveStealthMAS.Communication, AdaptiveStealthMAS.Environment, AdaptiveStealthMAS.Perception
using AdaptiveStealthMAS.Pathfinding, AdaptiveStealthMAS.BDI, AdaptiveStealthMAS.Agents
using AdaptiveStealthMAS.Simulation, AdaptiveStealthMAS.Experiments

# --- Helpers shared by the test files ------------------------------------------

# A plan where everything is floor except the cells the test cares about.
function make_plan(; objective = Pos(1, 10), entrance = Pos(10, 1),
                     guards = [Pos(1, 1), Pos(1, 3)], walls = Pos[])
    grid = fill('.', GRID_SIZE, GRID_SIZE)
    grid[walls] .= '#'
    grid[objective] = 'O'
    grid[entrance]  = 'E'
    for (i, p) in enumerate(guards)
        grid[p] = Char('0' + i)
    end
    [String(grid[r, :]) for r in 1:GRID_SIZE]
end

make_map(; guards = [Pos(1, 1), Pos(1, 3)], kw...) =
    parse_map(make_plan(; guards, kw...); guard_facings = fill(S, length(guards)))

# A world with the agents placed by hand ("teleported") where the test needs
# them. Guards start on the top row; `guards` overrides the first positions.
function make_world(; intruder = Pos(8, 8), guards = Pos[], walls = Pos[],
                      n_guards = 2, params = Params())
    starts = [Pos(1, 2i - 1) for i in 1:max(n_guards, length(guards))]
    w = new_world(make_map(; guards = starts, walls), params)
    w.intruder.pos = intruder
    for (i, p) in enumerate(guards)
        w.guards[i].pos = p
    end
    w
end

guard_cells(w) = [g.pos for g in w.guards]

# Is q in the vision cone? Written independently of cone_cells on purpose.
function in_cone(pos::Pos, facing::Dir, depth::Int, q::Pos)
    rel, f = q - pos, delta(facing)
    k   = rel[1] * f[1] + rel[2] * f[2]              # steps forward
    lat = abs(rel[1] * f[2] - rel[2] * f[1])         # steps sideways
    1 <= k <= depth && lat <= k - 1
end

# Every map used by the project (all must respect the design rules in test_map.jl).
const PROJECT_MAPS = ["SIMPLE_MAP" => SIMPLE_MAP, "STRUCTURED_MAP" => STRUCTURED_MAP,
                      "STRUCTURED_MAP_3G" => STRUCTURED_MAP_3G]

# --- Tests ---------------------------------------------------------------------
@testset "AdaptiveStealthMAS" begin
    include("test_map.jl")
    include("test_environment.jl")
    include("test_perception.jl")
    include("test_beliefs.jl")
    include("test_pathfinding.jl")
    include("test_agents.jl")
    include("test_simulation.jl")
    include("test_experiments.jl")
end
