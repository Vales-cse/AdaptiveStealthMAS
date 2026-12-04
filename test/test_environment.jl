# Environment: invariants checked every turn of many random and BDI episodes
# (moves, facing, walls, alarm, capture, escape, timeout), plus the rules the
# invariants cannot see (which guard wins a conflict, capture when crossing).

@testset "Environment" begin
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
        # crossing each other counts even with capture_range = 0
        w = make_world(; intruder = Pos(8, 3), guards = [Pos(7, 3)], params = Params(capture_range = 0))
        step!(w, Dict(0 => MOVE_N, 1 => MOVE_S))
        @test w.status == CAPTURED
    end

    # Rare in play, so tested directly.
    @testset "one alarm only; CAPTURED beats ESCAPED" begin
        w = make_world(; intruder = Pos(2, 10))
        step!(w, Dict(0 => MOVE_N)); step!(w, Dict(0 => MOVE_S)); step!(w, Dict(0 => MOVE_N))
        @test w.alarms == [(1, Pos(1, 10))]                # re-entering fires nothing
        w = make_world(; intruder = Pos(9, 1), guards = [Pos(10, 3)])
        w.has_objective = true
        step!(w, Dict(0 => MOVE_S, 1 => MOVE_W))           # escapes and is caught
        @test w.status == CAPTURED
    end

    # After EVERY turn of random and BDI play the rules must hold (perception is
    # rebuilt independently with in_cone; BDI plans must be legal).
    @testset "invariants under random and BDI play" begin
        maps = [last.(PROJECT_MAPS);
                make_map(; guards = [Pos(1, 1), Pos(1, 3), Pos(1, 5)],
                           walls = [Pos(5, c) for c in 2:8])]
        problems = String[]
        for m in maps, seed in 1:200, players in (:random, COMMITMENTS..., :comm)   # BDI: each intruder strategy
            rng = Xoshiro(seed)
            w = new_world(m)
            bdi = players == :random ? Agent[] :
                  players == :comm   ? bdi_agents(m, rng; intruder = IntruderParams(commitment = :open_minded),
                                                  guard = GuardParams(communicate = true)) :
                                       bdi_agents(m, rng; intruder = IntruderParams(commitment = players))
            net, intruder_at = Network(), Dict{Int,Pos}()
            while w.status == RUNNING
                agents = [w.intruder; w.guards]
                delivered = deliverable!(net, w.t)
                intruder_at[w.t] = w.intruder.pos
                for msg in delivered      # one turn late, from a guard, and true
                    (msg.t == w.t - 1 && msg.sender in 1:length(w.guards)) || push!(problems, "message timing")
                    msg.type == :intruder_detected && msg.pos != intruder_at[msg.t] && push!(problems, "false sighting")
                    msg.type == :sensor_alert && msg.pos != m.objective && push!(problems, "false alarm")
                end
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
                actions = players == :random ?
                    Dict(id => rand(rng, instances(Action)) for id in agent_ids(w)) :
                    Dict(agent_id(a) => decide!(a, perceive(w, agent_id(a); inbox = addressed_to(delivered, agent_id(a))))
                         for a in bdi)
                foreach(a -> foreach(msg -> send!(net, msg), take_messages!(a)), bdi)
                for a in bdi
                    a isa Guard && a.kind ∉ (:patrol, :investigate, :pursue) && push!(problems, "guard intention")
                    a isa Intruder && a.kind ∉ (:objective, :escape, :evade) && push!(problems, "intruder intention")
                    all(q -> is_free(m, q), a.plan) || push!(problems, "plan in a wall")
                    all(manhattan(p, q) == 1 for (p, q) in zip(a.plan, a.plan[2:end])) ||
                        push!(problems, "plan not contiguous")
                end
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
                (w.status == ESCAPED) == (w.has_objective && w.intruder.pos == m.entrance && !close) ||
                    push!(problems, "escape status")
                (w.status == TIMEOUT) == (w.status ∉ (CAPTURED, ESCAPED) && w.t == w.params.max_turns) ||
                    push!(problems, "timeout")
            end
        end
        @test isempty(unique(problems))
    end
end
