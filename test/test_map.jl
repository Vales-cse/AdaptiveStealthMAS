# Map: parsing, validation, neighbourhood, and the design rules of every map.
# (helpers such as make_plan / make_map are defined in runtests.jl)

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
        @test_throws "rows"              parse_map(plan[1:9]; guard_facings = facings)
        @test_throws "unknown character" parse_map(put(Pos(5, 5), "?"); guard_facings = facings)
        @test_throws "one 'O'"           parse_map(put(Pos(1, 10), "."); guard_facings = facings)
        @test_throws "one 'E'"           parse_map(put(Pos(5, 5), "E"); guard_facings = facings)
        @test_throws "without gaps"      parse_map(put(Pos(1, 3), "3"); guard_facings = facings)
        # a guard starting next to the intruder would capture it before anyone moves
        @test_throws "capture range"     make_map(; guards = [Pos(1, 1), Pos(9, 1)])
    end

    @testset "neighbours: walls and border block, fixed N-E-S-W order" begin
        m = make_map(; walls = [Pos(5, 6)])
        @test neighbors(m, Pos(5, 5)) == [Pos(4, 5), Pos(6, 5), Pos(5, 4)]   # E is a wall
        @test neighbors(m, Pos(10, 10)) == [Pos(9, 10), Pos(10, 9)]           # corner
    end

    # Design rules from DECISIONS that EVERY project map must respect,
    # whatever its layout.
    @testset "design rules of $name" for (name, m) in PROJECT_MAPS
        r = reachable(m, m.entrance)
        @test m.objective in r                        # the objective can be reached
        @test all(in(r), m.guard_starts)              # no guard is walled in
        @test all(manhattan(g, m.objective) < manhattan(g, m.entrance) for g in m.guard_starts)
    end
end
