# Experiments: interval and aggregation.

@testset "Experiments" begin
    @testset "Wilson interval on known values" begin
        @test all(isapprox.(wilson(0, 10), (0.0, 0.2775); atol = 1e-4))
        @test all(isapprox.(wilson(50, 100), (0.4038, 0.5962); atol = 1e-4))
    end

    @testset "summarize: outcome counts, capture time over captured episodes only" begin
        r(status, cap) = EpisodeResult(status, 0, cap, nothing, 0, 0, 0, 0, 0, String[])
        s = summarize("hand", [r(CAPTURED, 10), r(CAPTURED, 20), r(ESCAPED, nothing), r(TIMEOUT, nothing)])
        @test (s.episodes, s.captured, s.escaped, s.timeouts) == (4, 2, 1, 1)
        @test s.mean_capture_time == 15.0
    end
end
