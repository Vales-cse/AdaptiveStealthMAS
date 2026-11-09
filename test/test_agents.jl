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
        @test sort(g.zone) == sort([p for p in CartesianIndices(m.walls) if dist[p] <= PATROL_RADIUS])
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
        # not seen any more: pursue while age <= PURSUE_MEMORY, aiming ahead of it
        log, pos, facing = drive!(g, m, pos, facing, PURSUE_MEMORY + 1; t0 = 1)
        @test [x.kind for x in log] == [fill(:pursue, PURSUE_MEMORY); :investigate]
        @test log[end].target == Pos(5, 10)          # moved E from (5,8), stopped by the border
        log, _, _ = drive!(g, m, pos, facing, 10; t0 = PURSUE_MEMORY + 2)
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

    @testset "blind intruder: fixed route whatever it sees, two plans" begin
        open_map = make_map(; guards = Pos[])
        route(guard_seen) = begin
            a = Intruder(open_map)
            extra = t -> (; seen = guard_seen ? [SeenAgent(1, Pos(2, 2), S)] : SeenAgent[])
            log, _, _ = drive!(a, open_map, open_map.entrance, N, 36; extra)
            [x.action for x in log]
        end
        @test route(true) == route(false)
        r = run_episode(open_map, bdi_agents)
        d = manhattan(open_map.entrance, open_map.objective)
        @test (r.status, r.turns, r.planner_calls) == (ESCAPED, 2d, 2)
        @test_throws "only :blind" Intruder(open_map; commitment = :open_minded)
    end
end
