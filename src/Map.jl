# ==============================================================================
#  Map
#  The STATIC part of the world: walls, objective, entrance/exit, start cells
#  and initial facings. Nothing here changes during an episode.
#
#  A map is written as a "plan" of characters (one string per row), exactly
#  like the PLANO of the reference example, and turned into a GridMap with
#  `parse_map`:
#
#      #  wall            .  floor
#      O  objective       E  entrance = exit (the intruder starts here and
#      1..9  guard starts                     must come back here to escape)
#
#  Depends on: (none)
# ==============================================================================
module Map

export Pos, Dir, N, E, S, W, Action, MOVE_N, MOVE_E, MOVE_S, MOVE_W, WAIT,
       delta, dir_of, move_towards, opposite, manhattan, action_towards,
       GridMap, parse_map, is_free, neighbors,
       GRID_SIZE, SIMPLE_PLAN, SIMPLE_MAP, STRUCTURED_PLAN, STRUCTURED_MAP,
       STRUCTURED_PLAN_3G, STRUCTURED_MAP_3G, INTRUDER_ID

# ------------------------------------------------------------------------------
# Positions, directions and actions
# ------------------------------------------------------------------------------
const Pos       = CartesianIndex{2}   # (row, column): can be added/subtracted like a vector
const GRID_SIZE = 10                  # every map is GRID_SIZE x GRID_SIZE

# Intruder id (guards are 1..n). Here, not in Environment, so agents can use it.
const INTRUDER_ID = 0

@enum Dir N E S W                     # facing of an agent (row 1 is the top, so N = row - 1)
@enum Action MOVE_N MOVE_E MOVE_S MOVE_W WAIT

# Unit vector of each direction. The order N, E, S, W is used everywhere
# (neighbors, tie-breaking...) so that results are deterministic.
const DELTAS = (Pos(-1, 0), Pos(0, 1), Pos(1, 0), Pos(0, -1))
const DIRS   = (N, E, S, W)

delta(d::Dir) = DELTAS[Int(d) + 1]               # Int(N) == 0, Int(E) == 1, ...
opposite(d::Dir) = DIRS[mod(Int(d) + 2, 4) + 1]  # N <-> S, E <-> W

# Direction of a move action; WAIT has no direction.
dir_of(a::Action) = a == WAIT ? nothing : DIRS[Int(a) + 1]
# The move action that goes in direction d.
move_towards(d::Dir) = Action(Int(d))

manhattan(a::Pos, b::Pos) = sum(abs.(Tuple(a - b)))   # L1 distance between two cells

# The move action from a to the ADJACENT cell b (WAIT if b is not adjacent).
function action_towards(a::Pos, b::Pos)
    i = findfirst(==(b - a), DELTAS)
    i === nothing ? WAIT : move_towards(DIRS[i])
end

# ------------------------------------------------------------------------------
# The map
# ------------------------------------------------------------------------------
struct GridMap
    walls::BitMatrix              # walls[p] == true  ->  p is not walkable
    objective::Pos                # cell the intruder must reach (fires the alarm)
    entrance::Pos                 # intruder start AND exit (same cell, see DECISIONS)
    intruder_facing::Dir          # initial facing of the intruder
    guard_starts::Vector{Pos}     # guard_starts[i] = start cell of guard i
    guard_facings::Vector{Dir}    # guard_facings[i] = initial facing of guard i
end

# A cell is free if it is inside the grid and not a wall. Cells outside the
# grid behave like walls: there is no need for an outer ring of '#'.
# The BitMatrix methods serve agents that know the walls but not the whole
# GridMap (guards must not know the objective).
is_free(walls::BitMatrix, p::Pos) = checkbounds(Bool, walls, p) && !walls[p]
is_free(m::GridMap, p::Pos) = is_free(m.walls, p)

# Free neighbours of p, always in the order N, E, S, W.
neighbors(walls::BitMatrix, p::Pos) = [p + d for d in DELTAS if is_free(walls, p + d)]
neighbors(m::GridMap, p::Pos) = neighbors(m.walls, p)

# Build a GridMap from a plan of characters, checking that the plan makes sense.
#   intruder_facing  initial facing of the intruder
#   guard_facings    initial facing of each guard, indexed by guard id
#   capture_range    no guard may start this close to the intruder (otherwise
#                    the episode would end with a capture before anyone moves)
function parse_map(plan::Vector{String}; intruder_facing::Dir = N,
                   guard_facings::Vector{Dir} = Dir[], capture_range::Int = 1)
    length(plan) == GRID_SIZE ||
        throw(ArgumentError("plan must have $GRID_SIZE rows, got $(length(plan))"))
    all(row -> length(row) == GRID_SIZE, plan) ||
        throw(ArgumentError("every row must have $GRID_SIZE characters"))

    walls     = falses(GRID_SIZE, GRID_SIZE)   # bit matrix, as in the reference example
    objective = Pos[]                           # vectors, so we can detect missing/duplicates
    entrance  = Pos[]
    guards    = Dict{Int,Pos}()                 # guard id -> start cell
    for p in CartesianIndices((GRID_SIZE, GRID_SIZE))
        ch = plan[p[1]][p[2]]
        if ch == '#'
            walls[p] = true
        elseif ch == 'O'
            push!(objective, p)
        elseif ch == 'E'
            push!(entrance, p)
        elseif isdigit(ch) && ch != '0'
            id = ch - '0'
            haskey(guards, id) && throw(ArgumentError("guard $id appears twice"))
            guards[id] = p
        elseif ch != '.'
            throw(ArgumentError("unknown character '$ch' at $(Tuple(p))"))
        end
    end

    length(objective) == 1 || throw(ArgumentError("plan needs exactly one 'O'"))
    length(entrance)  == 1 || throw(ArgumentError("plan needs exactly one 'E'"))
    n = length(guards)
    sort(collect(keys(guards))) == collect(1:n) ||
        throw(ArgumentError("guard ids must be 1..n without gaps"))
    length(guard_facings) == n ||
        throw(ArgumentError("expected $n guard facings, got $(length(guard_facings))"))

    starts = [guards[i] for i in 1:n]
    for (i, g) in enumerate(starts)
        manhattan(g, entrance[1]) > capture_range ||
            throw(ArgumentError("guard $i starts within capture range of the intruder"))
    end

    GridMap(walls, objective[1], entrance[1], intruder_facing, starts, copy(guard_facings))
end

# ------------------------------------------------------------------------------
# Maps used in the experiments
# ------------------------------------------------------------------------------
# Simple map: few walls. The entrance is in the bottom-left corner, the
# objective in the opposite corner, and both guards start near the objective.
const SIMPLE_PLAN = [
    "..........",
    "..##....O.",
    "..#..1....",   # guard 1
    ".......#..",
    "...##..#..",
    ".......2..",   # guard 2
    "..#.......",
    "..#..##...",
    "..#.......",
    "E.........",   # entrance / exit
]

const SIMPLE_MAP = parse_map(SIMPLE_PLAN; intruder_facing = N, guard_facings = [S, W])

# Structured map: wall segments make several lanes, no dead ends or single-door
# rooms (a pursued intruder can always run around a block). Both routes: 18 steps.
const STRUCTURED_PLAN = [
    ".........O",
    ".###.###..",
    "......#.1.",   # guard 1
    ".##.#.#.#.",
    "..#.....#.",
    "#.#.###...",
    "........2.",   # guard 2
    ".##.#.#.#.",
    "....#.....",
    "E.........",   # entrance / exit
]

const STRUCTURED_MAP = parse_map(STRUCTURED_PLAN; intruder_facing = N, guard_facings = [W, W])

# STRUCTURED_PLAN plus guard 3 on the west/north lane (2 vs 3 guards experiment).
const STRUCTURED_PLAN_3G = [
    ".........O",
    ".###.###..",
    "...3..#.1.",   # guard 3
    ".##.#.#.#.",
    "..#.....#.",
    "#.#.###...",
    "........2.",
    ".##.#.#.#.",
    "....#.....",
    "E.........",
]

const STRUCTURED_MAP_3G = parse_map(STRUCTURED_PLAN_3G; intruder_facing = N, guard_facings = [W, W, E])

end # module Map
