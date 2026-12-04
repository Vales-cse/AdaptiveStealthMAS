# Simulation: the architectural guarantees of run_episode and a scripted
# episode with a known ending.

# Agent that records everything it receives.
struct ProbeAgent <: Agent
    id::Int
    seen::Vector{Any}
end
Agents.decide!(a::ProbeAgent, p) = (push!(a.seen, p); WAIT)

# Guard that records its percepts and broadcasts one message every turn.
struct Chatter <: Agent
    id::Int
    seen::Vector{Percept}
end
Agents.decide!(a::Chatter, p) = (push!(a.seen, p); WAIT)
Agents.take_messages!(a::Chatter) = [Message(a.id, :all, :sensor_alert, a.seen[end].pos, a.seen[end].t)]

@testset "Simulation" begin
    # Hard rule: agents NEVER get the WorldState, only their own Percept.
    @testset "agents receive only their own Percept, once per turn" begin
        probes = [ProbeAgent(i, Any[]) for i in 0:2]
        run_episode(SIMPLE_MAP, (m, rng) -> probes; params = Params(max_turns = 4))
        for p in probes
            @test all(x -> x isa Percept && x.id == p.id, p.seen)
            @test [x.t for x in p.seen] == 0:3
        end
    end

    # The seed fixes the whole episode; agents use the episode RNG.
    @testset "same seed, same episode" begin
        bdi(seed) = run_episode(SIMPLE_MAP, bdi_agents; seed, trace = true).trace
        @test bdi(3) == bdi(3)
        @test length(unique(bdi.(1:20))) > 1
    end

    # Objective 5 cells north of the entrance, guard 1 two cells east of it.
    @testset "scripted episodes fill the result" begin
        m = make_map(; objective = Pos(5, 1), guards = [Pos(5, 3), Pos(1, 10)])
        agents(g1) = (_, _) -> [ScriptedAgent(0, "NNNNN SSSSS"), ScriptedAgent(1, g1),
                                ScriptedAgent(2, "")]
        r = run_episode(m, agents(""))                 # guard stays at distance 2
        @test (r.status, r.turns, r.alarm_turn, r.intruder_path_length) == (ESCAPED, 10, 5, 10)
        r = run_episode(m, agents("W"))                # guard steps next to the objective
        @test (r.status, r.capture_time) == (CAPTURED, 5)
    end

    @testset "messages: sent at t, read at t+1 by the other guards, all counted" begin
        probe, g1, g2 = ProbeAgent(0, Any[]), Chatter(1, Percept[]), Chatter(2, Percept[])
        r = run_episode(SIMPLE_MAP, (m, rng) -> [probe, g1, g2]; params = Params(max_turns = 4))
        @test [[(m.sender, m.t) for m in p.inbox] for p in g1.seen] == [[], [(2, 0)], [(2, 1)], [(2, 2)]]
        @test all(p -> isempty(p.inbox), probe.seen)       # the intruder is not on the network
        @test r.messages == 2 * 4
    end

    # Recorded before Stage 6 (map of the invariant test): change only if guards change on purpose.
    @testset "communicate = false reproduces the results before communication" begin
        m = make_map(; guards = [Pos(1, 1), Pos(1, 3), Pos(1, 5)], walls = [Pos(5, c) for c in 2:8])
        function outcome(c)
            make = (m, rng) -> bdi_agents(m, rng; intruder = IntruderParams(commitment = c),
                                          guard = GuardParams(communicate = false))
            rs = [run_episode(m, make; seed) for seed in 1:50]
            (count(r -> r.status == CAPTURED, rs), count(r -> r.status == ESCAPED, rs),
             count(r -> r.status == TIMEOUT, rs), sum(r -> r.turns, rs), sum(r -> r.messages, rs))
        end
        @test outcome(:blind) == (50, 0, 0, 369, 0)
        @test outcome(:open_minded) == (37, 13, 0, 925, 0)
    end
end
