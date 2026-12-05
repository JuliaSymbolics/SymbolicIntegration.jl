module SymbolicIntegrationRischIntegrateExt

import RischIntegrate
using SymbolicIntegration: SymbolicIntegration, RischIntegrateMethod
using Symbolics: Symbolics, Num
using SymbolicUtils: symtype

function SymbolicIntegration.integrate_rischintegrate(
        f::Num, x::Num, method::RischIntegrateMethod; kwargs...
    )
    result = try
        RischIntegrate.integrate(Symbolics.unwrap(f), Symbolics.unwrap(x); kwargs...)
    catch err
        if method.catch_errors && err isa Exception && parentmodule(typeof(err)) === RischIntegrate
            return unevaluated(f, x)
        end
        rethrow()
    end
    candidate = result isa Complex && iszero(imag(result)) ? real(result) : result
    value = candidate isa Num ? Symbolics.unwrap(candidate) : candidate
    if applicable(Num, value) && symtype(value) <: Real
        return Num(value)
    end
    method.catch_errors && return unevaluated(f, x)
    if parentmodule(typeof(result)) === RischIntegrate
        throw(
            ArgumentError(
                "the antiderivative contains root sums, which have no Symbolics.Num form; " *
                    "call RischIntegrate.integrate on the unwrapped terms to get it"
            )
        )
    end
    throw(
        ArgumentError(
            "RischIntegrate returned a result of type $(typeof(result)) that cannot be represented as a Symbolics.Num; " *
                "call RischIntegrate.integrate on the unwrapped terms for other output formats"
        )
    )
end

unevaluated(f::Num, x::Num) = Num(SymbolicIntegration.∫(Symbolics.unwrap(f), Symbolics.unwrap(x)))

end
