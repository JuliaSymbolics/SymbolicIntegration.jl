module SymbolicIntegrationRischIntegrateExt

using RischIntegrate: RischIntegrate
using SymbolicIntegration: SymbolicIntegration, RischIntegrateMethod
using Symbolics: Symbolics, Num

function SymbolicIntegration.integrate_rischintegrate(
        f::Num, x::Num, method::RischIntegrateMethod; kwargs...
    )
    result = try
        RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x); kwargs...)
    catch err
        no_answer = err isa Union{
            RischIntegrate.NotElementary, RischIntegrate.RischNotImplemented,
            RischIntegrate.TimedOut,
        }
        method.catch_errors && no_answer && return unevaluated(f, x)
        rethrow()
    end
    if result isa Union{
            RischIntegrate.IntegralWithRootSums,
            RischIntegrate.ComplexIntegralWithRootSums,
        }
        method.catch_errors && return unevaluated(f, x)
        throw(
            ArgumentError(
                "the antiderivative contains root sums, which have no Symbolics.Num form; " *
                    "call RischIntegrate.integrate on the unwrapped terms to get it"
            )
        )
    end
    return Num(result)
end

unevaluated(f::Num, x::Num) = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))

end
