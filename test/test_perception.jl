# Perception. Cone shape, seen agents and alarm are checked on every turn of
# the invariant test (test_environment.jl) against the independent in_cone.

@testset "Perception" begin
    @testset "walls block sight" begin
        w = make_world(; intruder = Pos(2, 5), guards = [Pos(5, 5)], walls = [Pos(3, 5)])
        w.guards[1].facing = N
        p = perceive(w, 1)
        @test Pos(4, 5) in p.visible && Pos(3, 4) in p.visible   # clear lines
        @test Pos(3, 5) ∉ p.visible && Pos(2, 5) ∉ p.visible     # wall and its shadow
        @test isempty(p.seen)                                    # intruder hidden
        w.intruder.pos = Pos(3, 4)
        @test perceive(w, 1).seen == [SeenAgent(INTRUDER_ID, Pos(3, 4), N)]
    end

    # Hard rule: agents never access the WorldState.
    @testset "no world references reach the agents" begin
        value_type(T) = T === Symbol || (T isa Union ? all(value_type, Base.uniontypes(T)) :   # Symbols are interned, never change
                        T <: Vector  ? value_type(eltype(T)) :
                        !ismutabletype(T) && all(value_type, fieldtypes(T)))
        @test value_type(Percept)                            # only immutable values
        @test !isdefined(Agents, :WorldState) && !isdefined(BDI, :WorldState)
    end
end
