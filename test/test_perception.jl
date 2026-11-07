# Perception. Range, depths and seen agents are also checked on every turn of
# the random-play invariant test (test_environment.jl).

rotate_cw(d::Pos) = Pos(d[2], -d[1])       # N -> E -> S -> W

@testset "Perception" begin
    c = Pos(5, 5)

    @testset "cone shape for each facing" begin
        north = [Pos(4, 5), Pos(3, 4), Pos(3, 5), Pos(3, 6),
                 Pos(2, 3), Pos(2, 4), Pos(2, 5), Pos(2, 6), Pos(2, 7)]
        offsets = [p - c for p in north]
        for d in (N, E, S, W)
            @test visible_cells(make_map(), c, d, 3) == sort([c + o for o in offsets])
            offsets = rotate_cw.(offsets)
        end
    end

    @testset "walls block sight" begin
        w = make_world(; intruder = Pos(2, 5), guards = [c], walls = [Pos(3, 5)])
        w.guards[1].facing = N
        p = perceive(w, 1)
        @test Pos(4, 5) in p.visible && Pos(3, 4) in p.visible   # clear lines
        @test Pos(3, 5) ∉ p.visible && Pos(2, 5) ∉ p.visible     # wall and its shadow
        @test isempty(p.seen)                                    # intruder hidden
        w.intruder.pos = Pos(3, 4)
        @test perceive(w, 1).seen == [SeenAgent(INTRUDER_ID, Pos(3, 4), N)]
    end

    @testset "alarm seen only while its cell is visible" begin
        # objective (1,10): guard 1 looks at it, guard 2 looks away
        w = make_world(; intruder = Pos(2, 10), guards = [Pos(4, 10), Pos(4, 8)])
        w.guards[1].facing = N
        @test perceive(w, 1).alarm === nothing
        step!(w, Dict(INTRUDER_ID => MOVE_N))
        step!(w, Dict{Int,Action}())                         # still flashing a turn later
        @test perceive(w, 1).alarm == w.map.objective
        @test perceive(w, 2).alarm === nothing
    end

    # Hard rule: agents never access the WorldState.
    @testset "no world references reach the agents" begin
        value_type(T) = T isa Union ? all(value_type, Base.uniontypes(T)) :
                        T <: Vector  ? value_type(eltype(T)) :
                        !ismutabletype(T) && all(value_type, fieldtypes(T))
        @test value_type(Percept)                            # only immutable values
        @test !isdefined(Agents, :WorldState) && !isdefined(BDI, :WorldState)
    end
end
