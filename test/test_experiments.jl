# Experiments: interval, aggregation and reproducibility.

@testset "Experiments" begin
    @testset "Wilson interval on known values" begin
        @test all(isapprox.(wilson(0, 10), (0.0, 0.2775); atol = 1e-4))
        @test all(isapprox.(wilson(50, 100), (0.4038, 0.5962); atol = 1e-4))
    end

    @testset "summarize counts outcomes and averages" begin
        r(status, cap, path, calls, mind, modes) =
            EpisodeResult(status, 0, cap, nothing, path, 0, calls, mind, modes, String[])
        rs = [r(CAPTURED, 10, 8, 2, 0, 1), r(CAPTURED, 20, 12, 4, 2, 3), r(ESCAPED, nothing, 36, 3, 1, 4),
              r(TIMEOUT, nothing, 20, 3, 1, 0)]
        s = summarize("hand", rs)
        @test (s.episodes, s.captured, s.escaped, s.timeouts) == (4, 2, 1, 1)
        @test s.mean_capture_time == 15.0                  # captured episodes only
        @test (s.mean_path_length, s.mean_planner_calls, s.mean_messages) == (19.0, 3.0, 0.0)
        @test (s.mean_mind_changes, s.mean_guard_mode_changes) == (1.0, 2.0)
    end

    @testset "same seeds, same summary" begin
        configs = [Config(name = "blind", intruder = IntruderParams(commitment = :blind)),
                   Config(name = "open")]
        summaries() = [summarize(c.name, run_config(c, 1:20)) for c in configs]
        @test summaries() == summaries()
    end
end
