# Beliefs, fed with hand-made percepts (no world needed).

percept(t, seen = SeenAgent[]; alarm = nothing) = Percept(t, 1, Pos(5, 5), N, Pos[], seen, alarm)

@testset "Beliefs: last known position is retained and ages" begin
    g = GuardBeliefs()
    update_beliefs!(g, percept(3, [SeenAgent(INTRUDER_ID, Pos(2, 2), E)]))
    update_beliefs!(g, percept(4; alarm = Pos(1, 10)))
    for t in 5:6
        update_beliefs!(g, percept(t))
    end
    @test last_known(g, INTRUDER_ID) == Sighting(Pos(2, 2), E, 3)
    @test sighting_age(g, INTRUDER_ID) == 3
    @test g.alarm == (4, Pos(1, 10))                       # kept once seen
    update_beliefs!(g, percept(7, [SeenAgent(INTRUDER_ID, Pos(2, 3), E)]))
    @test sighting_age(g, INTRUDER_ID) == 0                # new sighting resets the age

    # The intruder keeps one sighting per guard.
    b = IntruderBeliefs()
    update_beliefs!(b, percept(1, [SeenAgent(1, Pos(3, 3), S), SeenAgent(2, Pos(6, 6), W)]))
    update_beliefs!(b, percept(2, [SeenAgent(2, Pos(6, 5), W)]))
    @test (sighting_age(b, 1), sighting_age(b, 2), sighting_age(b, 3)) == (1, 0, nothing)
    @test last_known(b, 1).pos == Pos(3, 3)
end
