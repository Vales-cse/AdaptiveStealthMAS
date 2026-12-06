# Beliefs, fed with hand-made percepts (no world needed).

percept(t, seen = SeenAgent[]; alarm = nothing, inbox = Message[]) =
    Percept(t, 1, Pos(5, 5), N, Pos[], seen, alarm, inbox)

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

@testset "Beliefs: a reported sighting replaces mine only if newer" begin
    told(t, type, pos, when) = percept(t; inbox = [Message(2, :all, type, pos, when)])
    g = GuardBeliefs()
    update_beliefs!(g, percept(3, [SeenAgent(INTRUDER_ID, Pos(2, 2), E)]))
    update_beliefs!(g, told(4, :intruder_detected, Pos(9, 9), 2))
    @test last_known(g, INTRUDER_ID) == Sighting(Pos(2, 2), E, 3)          # older: ignored
    update_beliefs!(g, told(5, :intruder_detected, Pos(3, 3), 4))
    @test last_known(g, INTRUDER_ID) == Sighting(Pos(3, 3), nothing, 4)    # newer: adopted, no facing
    update_beliefs!(g, told(6, :sensor_alert, Pos(1, 10), 5))
    @test g.alarm == (5, Pos(1, 10))
end

@testset "Beliefs: danger rises on a sighting and decays with its age" begin
    m = make_map(; walls = [Pos(6, 5)])               # wall right in front of the guard
    guard = [SeenAgent(1, Pos(5, 5), S)]
    b = IntruderBeliefs()
    update_danger!(b, m, percept(0, guard), 0.7, 2, 3)
    @test b.danger[Pos(5, 7)] == 1.0                  # within reach (2 steps)
    @test b.danger[Pos(8, 7)] == 1.0                  # in the believed cone
    @test b.danger[Pos(8, 5)] == 0.0                  # in the cone but behind the wall
    @test b.danger[Pos(1, 1)] == 0.0                  # far away
    for t in 1:2
        update_danger!(b, m, percept(t), 0.7, 2, 3)         # guard not seen
    end
    @test b.danger[Pos(8, 7)] ≈ 0.7^2                 # decay^age
    update_danger!(b, m, percept(3, guard), 0.7, 2, 3)
    @test b.danger[Pos(8, 7)] == 1.0                  # seen again
end
