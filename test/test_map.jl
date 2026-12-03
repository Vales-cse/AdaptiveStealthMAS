# Map: parsing, validation, and the design rules every project map must respect.

@testset "Map" begin
    @testset "parse_map reads the plan" begin
        # guard 1 is written AFTER guard 2 in reading order: ids, not position, decide
        m = make_map(; objective = Pos(2, 9), guards = [Pos(6, 8), Pos(3, 6)],
                       walls = [Pos(1, 3), Pos(5, 5)])
        @test (m.objective, m.entrance) == (Pos(2, 9), Pos(10, 1))
        @test m.guard_starts == [Pos(6, 8), Pos(3, 6)]
        @test findall(m.walls) == [Pos(1, 3), Pos(5, 5)]
    end

    @testset "parse_map rejects invalid plans, for the right reason" begin
        plan = make_plan()
        put(p, ch) = (q = copy(plan); q[p[1]] = q[p[1]][1:p[2]-1] * ch * q[p[1]][p[2]+1:end]; q)
        facings = [S, S]
        @test_throws "unknown character" parse_map(put(Pos(5, 5), "?"); guard_facings = facings)
        @test_throws "one 'O'"           parse_map(put(Pos(1, 10), "."); guard_facings = facings)
        @test_throws "without gaps"      parse_map(put(Pos(1, 3), "3"); guard_facings = facings)
        @test_throws "capture range"     make_map(; guards = [Pos(1, 1), Pos(9, 1)])
    end

    @testset "design rules of $name" for (name, m) in PROJECT_MAPS
        dist = bfs_distances(m.walls, m.entrance)
        @test dist[m.objective] < UNREACHABLE                         # objective reachable
        @test all(dist[g] < UNREACHABLE for g in m.guard_starts)      # no guard walled in
        @test all(manhattan(g, m.objective) < manhattan(g, m.entrance) for g in m.guard_starts)
    end

    # No traps: blocking any one free cell keeps the others connected.
    @testset "$name has no traps" for (name, m) in ["STRUCTURED_MAP" => STRUCTURED_MAP,
                                                     "STRUCTURED_MAP_3G" => STRUCTURED_MAP_3G]
        free = [p for p in CartesianIndices(m.walls) if !m.walls[p]]
        function connected_without(c)
            walls = copy(m.walls); walls[c] = true
            dist = bfs_distances(walls, c == m.entrance ? m.objective : m.entrance)
            all(p -> p == c || dist[p] < UNREACHABLE, free)
        end
        @test all(connected_without, free)
    end
end
