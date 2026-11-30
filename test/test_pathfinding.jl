# A*: optimal with unit cost, avoids expensive cells, deterministic.

@testset "Pathfinding" begin
    # Unit cost: same length as BFS, on a wall across row 5 with a gap at column 10.
    walls = make_map(; walls = [Pos(5, c) for c in 1:9]).walls
    from, to = Pos(1, 1), Pos(10, 1)
    path = astar(walls, from, to)
    @test length(path) == bfs_distances(walls, from)[to] && last(path) == to
    @test astar(walls, from, to) == path                                  # deterministic
    @test astar(walls, from, Pos(5, 1)) === nothing                       # target is a wall

    # Expensive band on row 5: detour via column 10; a cheap band is crossed.
    open_walls = falses(GRID_SIZE, GRID_SIZE)
    band(c) = (cost = ones(GRID_SIZE, GRID_SIZE); cost[5, 1:9] .= c; cost)
    @test Pos(5, 10) in astar(open_walls, from, to; cost = band(100.0))
    @test length(astar(open_walls, from, to; cost = band(2.0))) == 9
end
