# Environment: one testset per rule of step! (see the header of Environment.jl),
# plus invariants checked on many random episodes.

@testset "Environment" begin
    @testset "move updates facing; blocked move = WAIT and keeps it" begin
        w = make_world(; intruder = Pos(5, 5), walls = [Pos(5, 6)])
        ev = step!(w, Dict(0 => MOVE_E))                   # wall
        @test (w.intruder.pos, w.intruder.facing, ev.blocked) == (Pos(5, 5), N, [0])
        w = make_world(; intruder = Pos(10, 10))
        step!(w, Dict(0 => MOVE_S))                        # border
        @test (w.intruder.pos, w.intruder.facing) == (Pos(10, 10), N)
        step!(w, Dict(0 => MOVE_W))                        # normal move
        @test (w.intruder.pos, w.intruder.facing) == (Pos(10, 9), W)
    end

    @testset "guard conflicts" begin
        # same target: the lowest id wins, whatever side it comes from
        w = make_world(; guards = [Pos(3, 5), Pos(3, 3)])
        step!(w, Dict(1 => MOVE_W, 2 => MOVE_E))
        @test guard_cells(w) == [Pos(3, 4), Pos(3, 3)]
        # swap: both stay
        w = make_world(; guards = [Pos(3, 3), Pos(3, 4)])
        step!(w, Dict(1 => MOVE_E, 2 => MOVE_W))
        @test guard_cells(w) == [Pos(3, 3), Pos(3, 4)]
        # following a guard is allowed...
        w = make_world(; guards = [Pos(3, 3), Pos(3, 4)])
        step!(w, Dict(1 => MOVE_E, 2 => MOVE_E))
        @test guard_cells(w) == [Pos(3, 4), Pos(3, 5)]
        # ...but not if the leader is blocked (cancellation propagates)
        w = make_world(; guards = [Pos(3, 3), Pos(3, 4)], walls = [Pos(3, 5)])
        step!(w, Dict(1 => MOVE_E, 2 => MOVE_E))
        @test guard_cells(w) == [Pos(3, 3), Pos(3, 4)]
    end

    @testset "capture" begin
        # adjacent after moving -> captured, even if the guard looks away
        w = make_world(; intruder = Pos(8, 3), guards = [Pos(6, 3)])
        w.guards[1].facing = N
        ev = step!(w, Dict(0 => MOVE_N))
        @test w.status == CAPTURED && ev.captured_by == [1]
        # distance 2 -> still free
        w = make_world(; intruder = Pos(8, 3), guards = [Pos(5, 3)])
        step!(w, Dict(0 => MOVE_N))
        @test w.status == RUNNING
        # crossing each other counts even with capture_range = 0
        w = make_world(; intruder = Pos(8, 3), guards = [Pos(7, 3)], params = Params(capture_range = 0))
        step!(w, Dict(0 => MOVE_N, 1 => MOVE_S))
        @test w.status == CAPTURED
    end

    @testset "objective fires one alarm; the exit opens only afterwards" begin
        w = make_world(; intruder = Pos(9, 1))
        step!(w, Dict(0 => MOVE_S))                        # on the exit, no objective yet
        @test w.status == RUNNING
        w.intruder.pos = Pos(2, 10)
        ev = step!(w, Dict(0 => MOVE_N))
        @test w.has_objective && ev.alarm == Pos(1, 10) && w.alarms == [(2, Pos(1, 10))]
        step!(w, Dict(0 => MOVE_S)); step!(w, Dict(0 => MOVE_N))   # leave and re-enter
        @test length(w.alarms) == 1
        w.intruder.pos = Pos(9, 1)
        step!(w, Dict(0 => MOVE_S))
        @test w.status == ESCAPED
    end

    @testset "terminal priority CAPTURED > ESCAPED > TIMEOUT" begin
        w = make_world(; intruder = Pos(9, 1), guards = [Pos(10, 3)])
        w.has_objective = true
        step!(w, Dict(0 => MOVE_S, 1 => MOVE_W))           # escapes and is caught
        @test w.status == CAPTURED
        w = make_world(; intruder = Pos(9, 1), params = Params(max_turns = 1))
        w.has_objective = true
        step!(w, Dict(0 => MOVE_S))                        # escapes on the last turn
        @test w.status == ESCAPED
        @test_throws ArgumentError step!(w, Dict{Int,Action}())   # finished stays finished
    end

    # Random actions on many seeds: after EVERY turn the rules must hold.
    # This catches combinations nobody thought of when writing the tests above,
    # and the same checks can later run with the real (BDI) agents.
    @testset "invariants under random play" begin
        maps = [last.(PROJECT_MAPS);
                make_map(; guards = [Pos(1, 1), Pos(1, 3), Pos(1, 5)],
                           walls = [Pos(5, c) for c in 2:8])]
        problems = String[]
        for m in maps, seed in 1:200
            rng = Xoshiro(seed)
            w = new_world(m)
            while w.status == RUNNING
                agents = [w.intruder; w.guards]
                # perception: what each agent would receive at the start of this turn
                for a in agents
                    p = perceive(w, a.id)
                    depth = a.id == INTRUDER_ID ? w.params.intruder_vision_depth :
                                                  w.params.guard_vision_depth
                    expected = sort([q for q in CartesianIndices(m.walls)
                                     if in_cone(a.pos, a.facing, depth, q) && is_free(m, q) &&
                                        line_of_sight(m, a.pos, q)])
                    p.visible == expected || push!(problems, "visible cells")
                    truly = [SeenAgent(o.id, o.pos, o.facing) for o in agents
                             if o.id != a.id && o.pos in expected]
                    p.seen == truly || push!(problems, "seen agents")
                    p.alarm == (w.has_objective && m.objective in expected ? m.objective : nothing) ||
                        push!(problems, "alarm in percept")
                end
                before = [(a.pos, a.facing) for a in agents]
                actions = Dict(id => rand(rng, instances(Action)) for id in agent_ids(w))
                step!(w, actions)
                for (a, (pos0, facing0)) in zip(agents, before)
                    d = dir_of(actions[a.id])
                    moved = a.pos != pos0
                    is_free(m, a.pos) || push!(problems, "agent in a wall")
                    !moved || a.pos == pos0 + delta(d) || push!(problems, "illegal move")
                    a.facing == (moved ? d : facing0) || push!(problems, "wrong facing")
                end
                allunique(guard_cells(w)) || push!(problems, "two guards on one cell")
                w.has_objective == (length(w.alarms) == 1) || push!(problems, "alarm count")
                close = any(manhattan(g.pos, w.intruder.pos) <= w.params.capture_range for g in w.guards)
                close == (w.status == CAPTURED) || push!(problems, "capture status")
                w.status == ESCAPED && !(w.has_objective && w.intruder.pos == m.entrance) &&
                    push!(problems, "escaped without objective")
                (w.status == TIMEOUT) == (w.status ∉ (CAPTURED, ESCAPED) && w.t == w.params.max_turns) ||
                    push!(problems, "timeout")
            end
        end
        @test isempty(unique(problems))
    end
end
