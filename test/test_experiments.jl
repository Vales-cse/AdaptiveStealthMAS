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

    @testset "CSV: same seeds give byte-identical files, defaults list no changes" begin
        cs = [Config(name = "simple, blind", intruder = IntruderParams(commitment = :blind)), Config(name = "open")]
        function file()
            path = joinpath(mktempdir(), "t.csv")
            redirect_stdout(devnull) do
                write_csv(path, csv_rows("t", cs, 1:5, run_experiment("t", cs; seeds = 1:5)))
            end
            read(path)
        end
        a = file()
        @test a == file()
        @test count(==(UInt8('\n')), a) == 1 + 2              # header + one row per config
        @test Experiments.changes(cs[1]) == ""                # IntruderParams() is blind by default
        @test Experiments.role.(cs) == ["baseline", "MVP"]
    end
end
