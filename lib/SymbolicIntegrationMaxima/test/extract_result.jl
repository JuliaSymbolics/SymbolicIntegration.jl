using Test
using SymbolicIntegrationMaxima

@testset "Maxima result extraction" begin
    start = SymbolicIntegrationMaxima.RESULT_START
    stop = SymbolicIntegrationMaxima.RESULT_END
    for prefix in ("", "(%i1) ", "(%i42)\t")
        output = "$(prefix)$(start)\n2\n$(stop)\n"
        @test SymbolicIntegrationMaxima.extract_result(output, "1+1") == "2"
    end
end
