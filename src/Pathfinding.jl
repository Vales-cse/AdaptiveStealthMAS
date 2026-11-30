# ==============================================================================
#  Pathfinding
#  Deterministic A* on the walls (guards can use it without the GridMap).
#  Optional cost matrix = cost of entering each cell (default 1).
#
#  Depends on: Map
# ==============================================================================
module Pathfinding

using ..Map

export astar, path_cost, bfs_distances, UNREACHABLE

const UNREACHABLE = typemax(Int) ÷ 2

# Cells to walk from `from` to `to` (`from` excluded). Pos[] if already there,
# nothing if unreachable. Ties: smallest (f, h, insertion order); N,E,S,W order.
# Costs >= 1 keep the Manhattan heuristic admissible (optimal path).
function astar(walls::BitMatrix, from::Pos, to::Pos; cost::Union{Nothing,Matrix{Float64}} = nothing)
    cost === nothing || all(>=(1.0), cost) ||
        throw(ArgumentError("every cell cost must be >= 1 (Manhattan heuristic)"))
    (is_free(walls, from) && is_free(walls, to)) || return nothing
    step(q) = cost === nothing ? 1.0 : cost[q]
    g    = fill(Inf, size(walls))            # best known cost from `from`
    prev = Dict{Pos,Pos}()
    open = Tuple{Float64,Int,Int,Pos}[]      # (f, h, order, cell), linear scan
    order = 0
    g[from] = 0.0
    push!(open, (manhattan(from, to), manhattan(from, to), order, from))
    while !isempty(open)
        i = argmin(open)                     # lexicographic on the tuple
        p = open[i][4]
        deleteat!(open, i)
        if p == to
            path = Pos[]
            while p != from
                pushfirst!(path, p)
                p = prev[p]
            end
            return path
        end
        for q in neighbors(walls, p)
            g[p] + step(q) < g[q] || continue
            g[q], prev[q] = g[p] + step(q), p
            h = manhattan(q, to)
            order += 1
            filter!(x -> x[4] != q, open)    # one entry per cell
            push!(open, (g[q] + h, h, order, q))
        end
    end
    nothing
end

# Total cost of the cells entered along a path.
path_cost(cost::Matrix{Float64}, path::Vector{Pos}) = sum(q -> cost[q], path; init = 0.0)

# Steps from `start` to every cell (BFS), UNREACHABLE where it cannot go.
function bfs_distances(walls::BitMatrix, start::Pos)
    dist = fill(UNREACHABLE, size(walls))
    is_free(walls, start) || return dist
    dist[start] = 0
    queue = [start]
    while !isempty(queue)
        p = popfirst!(queue)
        for q in neighbors(walls, p)
            dist[q] == UNREACHABLE || continue
            dist[q] = dist[p] + 1
            push!(queue, q)
        end
    end
    dist
end

end # module Pathfinding
