# A*: shortest, legal, deterministic; nothing when there is no way.

walk_ok(walls, from, path) =
    all(is_free(walls, q) && manhattan(p, q) == 1 for (p, q) in zip([from; path[1:end-1]], path))

@testset "Pathfinding" begin
    # wall across row 5 with a single gap at column 10
    walls = make_map(; walls = [Pos(5, c) for c in 1:9]).walls
    from, to = Pos(1, 1), Pos(10, 1)
    path = astar(walls, from, to)
    @test length(path) == bfs_distances(walls, from)[to]     # shortest
    @test last(path) == to && walk_ok(walls, from, path)     # legal steps, start excluded
    @test astar(walls, from, to) == path                     # deterministic
    @test astar(walls, from, from) == Pos[]

    closed = make_map(; walls = [Pos(5, c) for c in 1:10]).walls
    @test astar(closed, from, to) === nothing
    @test bfs_distances(closed, from)[to] == UNREACHABLE
end
