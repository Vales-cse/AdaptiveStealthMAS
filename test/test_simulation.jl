# Simulation: the architectural guarantees of run_episode, plus a few short
# scripted episodes that must end in a known way.

# Agent that records everything it receives.
struct ProbeAgent <: Agent
    id::Int
    seen::Vector{Any}
end
Agents.decide!(a::ProbeAgent, p) = (push!(a.seen, p); WAIT)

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

    # Reproducibility: the seed fixes the whole episode, and agents use the
    # RNG of the episode (not a global one).
    @testset "same seed, same episode" begin
        a = run_episode(SIMPLE_MAP, random_agents; seed = 3, trace = true)
        b = run_episode(SIMPLE_MAP, random_agents; seed = 3, trace = true)
        c = run_episode(SIMPLE_MAP, random_agents; seed = 4, trace = true)
        @test a.trace == b.trace
        @test a.trace != c.trace
    end

    # Small map: objective 5 cells north of the entrance, guard 1 two cells
    # east of the objective. The intruder walks there and back.
    @testset "scripted episodes end as expected" begin
        m = make_map(; objective = Pos(5, 1), guards = [Pos(5, 3), Pos(1, 10)])
        agents(g1) = (_, _) -> [ScriptedAgent(0, "NNNNN SSSSS"), ScriptedAgent(1, g1),
                                ScriptedAgent(2, "")]
        r = run_episode(m, agents(""))                 # guard stays at distance 2
        @test (r.status, r.turns, r.alarm_turn, r.intruder_path_length) == (ESCAPED, 10, 5, 10)
        r = run_episode(m, agents("W"))                # guard steps next to the objective
        @test (r.status, r.capture_time) == (CAPTURED, 5)
        r = run_episode(m, agents(""); params = Params(max_turns = 4))
        @test (r.status, r.turns) == (TIMEOUT, 4)
    end
end
