# BDI agents driven by hand-made percepts: one testset per behaviour rule.

see(t, id, pos, facing; seen = SeenAgent[], alarm = nothing) =
    Percept(t, id, pos, facing, Pos[], seen, alarm)

# Apply an action like the environment does (walls only, no other agents).
function walk(m, pos, facing, a)
    d = dir_of(a)
    d === nothing && return pos, facing
    is_free(m, pos + delta(d)) ? (pos + delta(d), d) : (pos, facing)
end

# Drive one agent for `turns` turns; `extra(t)` adds seen agents / alarm.
function drive!(a, m, pos, facing, turns; t0 = 0, extra = t -> (;))
    log = []
    for t in t0:t0 + turns - 1
        action = decide!(a, see(t, agent_id(a), pos, facing; extra(t)...))
        push!(log, (; t, pos, action, kind = a.kind, target = a.target))
        pos, facing = walk(m, pos, facing, action)
    end
    log, pos, facing
end

@testset "Agents" begin
    m = make_map(; guards = [Pos(5, 5), Pos(1, 1)])

    @testset "guard patrols random waypoints inside its zone" begin
        g = Guard(1, m, Xoshiro(1))
        dist = bfs_distances(m.walls, Pos(5, 5))
        @test sort(g.zone) == sort([p for p in CartesianIndices(m.walls) if dist[p] <= g.params.patrol_radius])
        log, _, _ = drive!(g, m, Pos(5, 5), S, 60)
        @test all(x -> x.kind == :patrol && x.target in g.zone, log)
        @test length(unique(x.target for x in log)) >= 2
        @test length(unique(x.pos for x in log)) > 5            # it really walks
    end

    @testset "guard pursues a fresh sighting, investigates when lost, then patrols" begin
        g = Guard(1, m, Xoshiro(1))
        intruder = [SeenAgent(INTRUDER_ID, Pos(5, 8), E)]
        log, pos, facing = drive!(g, m, Pos(5, 5), E, 1; extra = t -> (; seen = intruder))
        @test log[1].kind == :pursue && log[1].target == Pos(5, 8)
        @test manhattan(pos, Pos(5, 8)) < manhattan(Pos(5, 5), Pos(5, 8))   # step closer
        # not seen any more: pursue while age <= pursue_memory, aiming ahead of it
        log, pos, facing = drive!(g, m, pos, facing, g.params.pursue_memory + 1; t0 = 1)
        @test [x.kind for x in log] == [fill(:pursue, g.params.pursue_memory); :investigate]
        @test log[end].target == Pos(5, 10)          # moved E from (5,8), stopped by the border
        log, _, _ = drive!(g, m, pos, facing, 10; t0 = g.params.pursue_memory + 2)
        i = findfirst(x -> x.pos == Pos(5, 10), log)
        @test i !== nothing && log[i].kind == :patrol  # target reached, nothing found
    end

    @testset "guard investigates a seen alarm once" begin
        g = Guard(1, m, Xoshiro(1))
        log, _, _ = drive!(g, m, Pos(5, 5), N, 20; extra = t -> (; alarm = Pos(2, 2)))
        @test log[1].kind == :investigate && log[1].target == Pos(2, 2)
        i = findfirst(x -> x.pos == Pos(2, 2), log)
        @test i !== nothing && all(x -> x.kind == :patrol, log[i:end])  # alarm still visible
    end

    @testset "guard steps back after a blocked move" begin
        g = Guard(1, m, Xoshiro(1))
        a = decide!(g, see(0, 1, Pos(5, 5), N))
        @test a != WAIT
        @test decide!(g, see(1, 1, Pos(5, 5), N)) == move_towards(opposite(dir_of(a)))
    end

    # --- Intruder ---------------------------------------------------------------
    open_map = make_map(; guards = Pos[])
    intruder(c; kw...) = Intruder(open_map; params = IntruderParams(; commitment = c, kw...))
    route(a, m, extra = t -> (;); turns = 20) = [x.pos for x in first(drive!(a, m, m.entrance, N, turns; extra))]

    @testset "intruder without news: every strategy takes the same route, 2 A* calls" begin
        @test allequal(route(intruder(c), open_map) for c in COMMITMENTS)
        for c in COMMITMENTS
            r = run_episode(open_map, (m, rng) -> bdi_agents(m, rng; intruder = IntruderParams(commitment = c)))
            @test (r.status, r.planner_calls) == (ESCAPED, 2)
        end
        @test_throws "unknown commitment" intruder(:lazy)
    end

    @testset "reconsider: when each strategy drops its intention" begin
        guard_far = [SeenAgent(1, Pos(1, 10), S)]
        for (case, expected) in [(:news, (false, false, true)),     # blind, open young, open old
                                 (:invalid, (false, true, true)),
                                 (:unsafe, (false, false, true))]
            got = Bool[]
            for (c, t) in [(:blind, 1), (:open_minded, 1), (:open_minded, 5)]
                a = intruder(c)
                decide!(a, see(0, 0, open_map.entrance, N))               # plan, no danger
                seen = case == :invalid ? [SeenAgent(1, a.plan[1], S)] : guard_far
                case == :unsafe && (a.beliefs.danger[a.plan[3]] = 1.0)
                push!(got, Agents.reconsider(a, see(t, 0, open_map.entrance, N; seen)))
            end
            @test (case, Tuple(got)) == (case, expected)
        end
    end

    @testset "blind walks past a guard seen on its route; open-minded detours" begin
        guard = t -> (; seen = t >= 2 ? [SeenAgent(1, Pos(4, 2), S)] : SeenAgent[])
        @test route(intruder(:blind), open_map, guard) == route(intruder(:blind), open_map)
        @test route(intruder(:open_minded), open_map, guard) != route(intruder(:blind), open_map)
    end

    @testset "evade: in a guard's cone, hide out of its sight" begin
        m = make_map(; guards = Pos[], walls = [Pos(4, 6), Pos(5, 6)])
        a = Intruder(m; params = IntruderParams(commitment = :open_minded))
        decide!(a, see(0, 0, Pos(6, 5), N; seen = [SeenAgent(1, Pos(3, 5), S)]))
        @test a.kind == :evade && !line_of_sight(m, Pos(3, 5), a.target)
    end

    # Two corridors around a block, a guard seen in each one on alternate turns.
    @testset "open-minded does not oscillate between two guarded routes" begin
        m = make_map(; guards = Pos[], walls = [Pos(r, c) for r in 2:9 for c in 2:9])
        top, right = SeenAgent(1, Pos(1, 6), W), SeenAgent(2, Pos(6, 10), N)
        switches(params) = begin
            a, pos, facing, n = Intruder(m; params), m.entrance, N, 0
            for t in 0:15
                old = copy(a.plan)
                action = decide!(a, see(t, 0, pos, facing; seen = [isodd(t) ? top : right]))
                t > 0 && a.kind == :objective && a.plan != old[2:end] && (n += 1)
                pos, facing = walk(m, pos, facing, action)
            end
            n
        end
        @test switches(IntruderParams(commitment = :open_minded)) <= 1
        @test switches(IntruderParams(commitment = :open_minded, hysteresis = 0.0,
                                      path_hysteresis = 0.0, min_lifetime = 0)) > 5
    end
end
