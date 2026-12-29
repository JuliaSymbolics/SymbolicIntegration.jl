using SciMLTesting
using SymbolicIntegration

const INTENTIONAL_EXTENSIONS = (
    Base.gcdx,
    Base.imag,
    Base.lcm,
    Base.promote,
    Base.real,
    SymbolicIntegration.AbstractAlgebra.Generic.roots,
    SymbolicIntegration.Nemo.QQBarField,
    SymbolicIntegration.SymbolicUtils.promote_shape,
    SymbolicIntegration.SymbolicUtils.promote_symtype,
    typeof(SymbolicIntegration.PolyLog.reli),
    SymbolicIntegration.Elliptic.E,
    SymbolicIntegration.Elliptic.F,
    SymbolicIntegration.Elliptic.Pi,
    SymbolicIntegration.FresnelIntegrals.fresnelc,
    SymbolicIntegration.FresnelIntegrals.fresnels,
    SymbolicIntegration.PolyLog.reli,
    SymbolicIntegration.Symbolics._build_function,
    SymbolicIntegration.SpecialFunctions.gamma,
    typeof(SymbolicIntegration.SpecialFunctions.gamma),
)

run_qa(
    SymbolicIntegration;
    explicit_imports = true,
    ei_kwargs = (; all_qualified_accesses_are_public = (; ignore = (:CTarget, :_build_function))),
    aqua_kwargs = (; piracies = (; treat_as_own = INTENTIONAL_EXTENSIONS)),
)
