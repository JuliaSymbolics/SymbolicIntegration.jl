using Test
using SymbolicIntegrationMaxima

@testset "Maxima result extraction" begin
    start = SymbolicIntegrationMaxima.RESULT_START
    stop = SymbolicIntegrationMaxima.RESULT_END
    prefixes = ("", "(%i1) ", "(%i42)\t", "(%i1) (%i1) ", repeat("(%i1) ", 33), "(%i42)\t(%i42) ")
    for prefix in prefixes
        output = "$(prefix)$(start)\n2\n$(stop)\n"
        @test SymbolicIntegrationMaxima.extract_result(output, "1+1") == "2"
    end

    echoed_script = """
    printf(true, "$(start)~%~a~%$(stop)~%", string(1+1))
    some other failure
    """
    protocol_error = try
        SymbolicIntegrationMaxima.extract_result(echoed_script, "1+1")
    catch err
        err
    end
    @test protocol_error isa MaximaError
    @test protocol_error.kind === :protocol
end
