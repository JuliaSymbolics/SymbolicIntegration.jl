- [Risch Method](#risch-method)
  - [Overview](#overview)
  - [Usage](#usage)
  - [Configuration Options](#configuration-options)
    - [Constructor](#constructor)
    - [Options](#options)
      - [`use_algebraic_closure::Bool` (default: `false`)](#use_algebraic_closurebool-default-false)
      - [`catch_errors::Bool` (default: `true`)](#catch_errorsbool-default-true)
  - [Algorithm Components](#algorithm-components)
    - [Rational Function Integration (Chapter 2)](#rational-function-integration-chapter-2)
    - [Transcendental Function Integration (Chapters 5-6)](#transcendental-function-integration-chapters-5-6)
    - [Supporting Algorithms](#supporting-algorithms)
  - [Function Classes Supported](#function-classes-supported)
    - [Polynomial Functions](#polynomial-functions)
    - [Rational Functions](#rational-functions)
    - [Radicals of One Linear Radicand](@ref "Radicals of One Linear Radicand")
    - [Square Roots of One Quadratic Radicand](@ref "Square Roots of One Quadratic Radicand")
    - [Radicals of Polynomials of Degree 3 or More](@ref "Radicals of Polynomials of Degree 3 or More")
    - [Exponential Functions](#exponential-functions)
    - [Logarithmic Functions](#logarithmic-functions)
    - [Trigonometric Functions](#trigonometric-functions)
  - [Limitations](#limitations)
  - [Performance Considerations](#performance-considerations)
    - [When to Use Different Options](#when-to-use-different-options)
    - [Complexity](#complexity)
  - [Examples](#examples)
    - [Basic Usage](#basic-usage)
    - [Advanced Cases](#advanced-cases)
    - [Method Configuration](#method-configuration)
  - [Algorithm References](#algorithm-references)

# Risch Method

The Risch method is a complete algorithm for symbolic integration of elementary functions. It implements the algorithms from Manuel Bronstein's "Symbolic Integration I: Transcendental Functions".
Is implemented using [AbstractAlgebra.jl](https://nemocas.github.io/AbstractAlgebra.jl/dev/) and [Nemo.jl](https://nemocas.github.io/Nemo.jl/dev/).

## Overview

The Risch method is currently the primary integration method in SymbolicIntegration.jl. It provides exact symbolic integration for:

- **Rational functions**: Using the Rothstein-Trager method
- **Exponential functions**: Using differential field towers
- **Logarithmic functions**: Integration by parts and substitution
- **Trigonometric functions**: Transformation to exponential form
- **Complex root handling**: Exact arctangent terms

## Usage

```julia
using SymbolicIntegration, Symbolics
@variables x

# Explicit Risch method
integrate(1/(x^2 + 1), x, RischMethod())  # atan(x)

# Risch method with options
risch = RischMethod(catch_errors=false)
integrate(f, x, risch)
```

Risch converts finite `Float16`, `Float32`, and `Float64` coefficients to
their exact rational values before transforming the integrand. This keeps
argument scaling exact when reconstructing exponentials and trigonometric
functions. Computed coefficients can have large numerators and denominators.
Other floating-point types, including `BigFloat`, are unsupported.
A fractional power of a positive number, such as `3^(1//2)`, is first rounded to
its floating-point value.
Integrands with [radicals of one linear radicand](@ref "Radicals of One Linear Radicand")
need exact rational coefficients and exponents.

A bare numeric integrand is not transformed: a finite real constant `c`,
including a `BigFloat`, integrates to `c * x` with the value of `c` unchanged.
Unsigned constants are not covered.

## Configuration Options

### Constructor
```julia
RischMethod(; use_algebraic_closure=false, catch_errors=true)
```

### Options

#### `use_algebraic_closure::Bool` (default: `false`)
Controls whether the roots needed by the logarithmic part may be computed in an
algebraic closure instead of over the rationals.

- **`false`** (default): roots are taken over the rationals. Irreducible
  quadratic factors still give real antiderivatives, through the
  logarithm-to-arctangent conversion of Bronstein's Section 2.8.
- **`true`**: roots are computed in the algebraic closure, which yields the
  complex logarithmic form rather than arctangent terms.

```julia
integrate(1/(x^2 + 1), x, RischMethod())   # atan(x)
integrate(1/(x^2 - 2), x, RischMethod())   # logarithms of x ± sqrt(2)
```

For example, `use_algebraic_closure=true` integrates `1/(x^2 + 1)` into a
pair of conjugate logarithmic terms.

```jldoctest
julia> using SymbolicIntegration, Symbolics

julia> @variables x;

julia> result = integrate(1 / (x^2 + 1), x, RischMethod(use_algebraic_closure = true, catch_errors = false));

julia> !isempty(string(result))
true
```

#### `catch_errors::Bool` (default: `true`)
Controls error handling behavior.

- **`true`**: Returns unevaluated integrals for unsupported cases
- **`false`**: Throws exceptions for algorithmic failures

```julia
# Graceful error handling
integrate(unsupported_function, x, RischMethod(catch_errors=true))  # Returns ∫(f, x)

# Strict error handling  
integrate(unsupported_function, x, RischMethod(catch_errors=false))  # Throws exception
```

## Algorithm Components

The Risch method implementation includes:

### Rational Function Integration (Chapter 2)
- **Hermite reduction**: Simplifies rational functions
- **Rothstein-Trager method**: Finds logarithmic parts
- **Partial fraction decomposition**: Handles complex denominators
- **Complex root finding**: Produces arctangent terms

### Transcendental Function Integration (Chapters 5-6)
- **Differential field towers**: Handles nested transcendental functions
- **Risch algorithm**: Complete method for elementary functions
- **Primitive cases**: Direct integration
- **Hyperexponential cases**: Exponential function handling

### Supporting Algorithms
- **Expression analysis**: Converts symbolic expressions to algebraic form
- **Field extensions**: Builds differential field towers
- **Root finding**: Complex and rational root computation
- **Result conversion**: Transforms back to symbolic form

## Function Classes Supported

### Polynomial Functions
```julia
integrate(x^n, x)           # x^(n+1)/(n+1)
integrate(3*x^2 + 2*x + 1, x)  # x^3 + x^2 + x
```

### Rational Functions
```julia
integrate(1/x, x)               # log(x)
integrate(1/(x^2 + 1), x)       # atan(x)
integrate((x+1)/(x+2), x)       # x - log(2 + x)
```

#### Symbolic parameters

Symbols other than the integration variable are real constants, and Risch
computes with exact rational functions of them as coefficients. This is limited
to the shapes below, where `u` is `s*x` or `s*x + o`, and `c`, `s`, `o`, `b` and
`d` are *monomials*: products, quotients and integer powers of parameters and
numeric literals. A sum or difference involving a parameter, such as `a + 1` or
`(a - b)^2`, is not a monomial.

| Shape | Notes |
| --- | --- |
| Sums of `c*x^n` and `c/u^n` | `n <= 4` for monomials; pole orders add up to at most 2; each power or pole appears once |
| `c*exp(u)` | |
| `c*tan(u)` | |
| `c*atan(u)/(1 + u^2)` | |
| `c*exp(u)/(b + d*exp(u))` | |

In addition:

- at most three parameters, each a real scalar symbol, and neither they nor `x`
  named like `t1`;
- literals are integers or rationals within the `Int32` range, or finite
  `Float16`, `Float32` or `Float64` numbers;
- integer powers lie between `-4` and `4`;
- the expression has at most 64 nodes, counting a power as repeated
  multiplication.

A whole shape may be multiplied or divided by monomials, as in
`a*(x + 1/(x + b))`. A term of a sum may not itself be a multiplied or divided
sum, as in `x^3 + a*(x + 1/(x + b))`, and the shapes after the first row cannot
be terms of a sum.

The shape is read from the expression tree as written, after the automatic
simplification of Symbolics.

The primitive uses the integrand's written denominators or powers of them, up to
numeric factors. Each summand keeps its own divisor and scale. A divisor of a
whole sum is kept outside the primitive when a term would cancel part of it, as
in `(1 + a*x)/(a*b)`. For example, `x/(a/b)^2` integrates to `x^2/(2*(a/b)^2)`
and `1/(a*(x+b)^2)` integrates to `-1/(a*(x+b))`. A term that needs a new
denominator, such as the double pole in `x^3 + 1/(a*(x+b)^2)`, is unsupported.

Two simple poles use one scaled pair of logarithms, `scaled_pole_logs(n1, d1,
u1, n2, d2, u2)`, for `n1/d1*log(abs(u1)) + n2/d2*log(abs(u2))`. The returned
symbolic expression stores the written numerators, divisors and pole arguments
unevaluated in a `ScaledPoleLogs` evaluator. For `Float16` and `Float32` calls
with finite rational or floating-point arguments, it evaluates those written
trees with exact rational arithmetic and adaptive ball arithmetic (without
changing global precision), keeping results that are representable in the
working type finite even when intermediate sums, products, powers or residues
overflow, underflow or cancel—for example,
`512/(a*(x/16 + b)) + 512/(a*(x/16 + c))` at `a = 1/16`, `b = 2`, `c = 1/2`,
`1/(a*(x+b)) - 1/(a*(x+c))` at `(65504, 1/16, 32752, 16376)`, and
`1/(a^2*(x+b)) - 1/(a^2*(x+c))` at `(0, 256, 2, 0.5)`. `Float64`, `BigFloat`,
complex and generic scalar or automatic-differentiation calls evaluate the
written trees in their own working type. Differentiation uses each pole's
written divisor. Rational pole and exponential quotient logarithms retain the
written denominator. Tangent primitives can contain trigonometric logarithms.

```julia
@variables x a b
integrate(1 / (x + a), x, RischMethod())                  # log(abs(a + x))
integrate(1 / (x + a) + 1 / (x + b), x, RischMethod())    # ScaledPoleLogs(1, 1, a + x, 1, 1, b + x)(a, b, x)
integrate(1 / (x + a / b), x, RischMethod())              # log(abs(x + a / b))
integrate(1 / (x + a / b)^2, x, RischMethod())            # -1 / (x + a / b)
integrate(a * exp(a * x), x, RischMethod())               # exp(a*x), valid also at a = 0
```

A shape on the list can still have no answer. The method checks that the
antiderivative introduces no new singularities on the integrand's real domain:
it leaves `1 / (1 + a*x)^2` and `exp(a*x)` unevaluated when the generic formula
divides by a parameter that may vanish while the integrand stays defined.
Substituting a known parameter value before integration allows Risch to work
with that particular integrand.

Every other input with parameters is unsupported, and `RischMethod` treats it as
it would without parameter support.

### Radicals of One Linear Radicand

`RischMethod` integrates rational expressions in `x` and radicals of one
radicand `a*x + b` with rational coefficients and `a ≠ 0`. The radicals
can be written using `sqrt`, `cbrt`, or exact rational exponents such as
`(a*x + b)^(2//3)`. The method chooses `q` as the least common multiple of
the exponents' denominators, integrates in `u` with `u^q = a*x + b`, and
substitutes the real root back into the result.

An exact rational exponent with denominator one is an integer power. The
transformed rational function is integrated over the rationals with either
setting of `use_algebraic_closure`.

```julia
integrate(x * sqrt(1 + 3x), x, RischMethod())
```

For a cosine of a single square root with rational affine coefficients,
`RischMethod` sends the transformed integrand to the full Risch solver.
For products using the powers `1//2` and `3//2` of the same affine
radicand, the slope and intercept may be rational numbers or individual
symbols. The transformed integrand must be a polynomial in the new
variable of degree at most six. In the symbolic-coefficient fallback,
explicit integer powers in the input must have exponents between zero and
six, including powers of coefficient symbols. A symbolic slope that is
zero at evaluation gives a constant radicand and an ordinary polynomial
integral in `x`. For radicals times a polynomial cofactor, evaluating at
a negative radicand throws a `DomainError`, including a negative
intercept at zero slope.

A literal zero slope is unsupported because Symbolics reduces the
radicand to a constant. With a zero intercept, write the radicals as
`sqrt(b*x)` or `sqrt(b*x)^3`: Symbolics can distribute a power such as
`(b*x)^(3//2)` over the product, and that form is declined.

```julia
@variables x a b A B
integrate(cos(sqrt(x)), x, RischMethod())
integrate((a + b*x)^(3//2) * (A + B*x), x, RischMethod())
```

These results retain their exact formulas for evaluation with extra
precision at numeric arguments. This keeps the trigonometric phase
accurate at large arguments and avoids intermediate overflow in the
polynomial case. Irrational arguments such as `π` are enclosed at the
working precision, so a radicand that is negative at that precision
raises a `DomainError`. Only when the enclosure cannot decide the sign of
a radicand or cancel a result are irrational arguments rounded to the
result type, `BigFloat` if any argument is one and `Float64` otherwise.
Symbolics can differentiate the result with respect to the integration
variable.

Evaluation happens in the working precision of the supplied values, and the
domain check refuses a negative radicand only when it can decide the sign
there. It does not certify cancellation among Float64-rounded copies of an
irrational constant, such as `A = -Float64(π)` with `B = π`, which evaluates as
`-Float64(π) + π == 0.0`. It also does not detect a radicand that is negative
only below the working precision, such as an exact rational that approximates
`π` from below to 128 bits, with `x = π`.

When any denominator is even, use the antiderivative on real intervals with
`a*x + b > 0`. With only odd denominators, powers are interpreted using the
real odd root, including where `a*x + b < 0`. These formulas are valid on
open intervals away from the radicand's zero and poles, where the integrand
and antiderivative are defined. Each interval can have its own integration
constant.

Real forms of logarithmic terms need exact arithmetic on the real and
imaginary parts of the residues, which are algebraic numbers. Their cost
grows quickly with the degree of the irreducible polynomials that define the
residues, so this path declines residues of degree above
`max_radical_residue_degree` (default `4`). A declined integrand raises
`NotImplementedError` with `catch_errors=false` and is returned unevaluated
otherwise. The keyword raises or lowers the limit:

```julia
f = ((2x - 1)^(1//5) + (2x - 1)^(-1//3)) / (1 + x^2)  # residues of degree 30
integrate(f, x, RischMethod())                          # returns ∫(f, x)
integrate(x^(1//5) / (1 + x), x, RischMethod(); max_radical_residue_degree = 3)  # ∫(…, x)
```

### Substitution by a Derivative Factor

For an integrand consisting of an exact multiple of `g'(x)` times a square-
or cube-root power of `g(x)`, `RischMethod` can use `u = g(x)`. It matches
the factors symbolically and uses the linear-radicand method in `u`.

```julia
integrate(x^5 / sqrt(1 - x^6), x, RischMethod())  # -(1//3)*sqrt(1 - x^6)
```

The square-root example holds on `-1 < x < 1`. Supported cube-root powers
use the real cube root on both signs of the radicand. The substitution
declines positive cube-root powers whose antiderivative representation
would give an undefined derivative at a zero of the radicand.

Integer coefficients large enough that Symbolics' own derivative needs an
`Int64` product beyond the machine range (for example `2*A` for `A = 2^62`)
are differentiated by Symbolics in machine integers and overflow, as in other
results of the package. Passing `big(A)` avoids this.

### Integration by Parts

`RischMethod` can use one integration-by-parts step for products of
`asin(x)` or `acos(x)` with `x^2` or `x/sqrt(1 - x^2)`, and for
`log(x)/sqrt(x)`. It returns the result when it can integrate the entire
remainder.

```julia
integrate(x^2 * asin(x), x, RischMethod())
```

### Square Roots of One Quadratic Radicand

`RischMethod` uses Euler substitutions for rational expressions in `x` and
`sqrt(a*x^2 + b*x + c)` with rational coefficients. Exact half-integer
powers of the same radicand are also supported. Exact rational exponents
with denominator one count as integer powers. The substitution determines
the coefficient field independently of `use_algebraic_closure`.

The radicand must have a positive leading coefficient and no two distinct
real zeros. Its center `x₀ = -b/(2a)` must be a `Float64` value, or the
radicand must have no real zero and a vertex height `c/a - x₀²` of at least
`x₀²/2^40`.

The integrand must be finite on the whole real line. The substitution turns
it into a rational function of the Euler parameter `u`, which ranges over
`u > 0` for a radicand without real zeros and over each side of `u = 0` for
`u = x - x₀` at a repeated zero. Real poles are located with exact algebraic
arithmetic, and the other limits are proved from certified enclosures of the
poles. The integrand is declined when

- a real pole lies in the range of `u`, which is a singularity of the
  integrand;
- two poles lie within `2^-19` of their modulus of each other, such as a
  conjugate pair `c ± ih` with `h ≤ 2^-20 |c|`, whose terms cancel in
  floating point;
- for a radicand without real zeros, a nonzero pole lies more than `2^10`
  times nearer to `u = 0` or farther from it than the vertex half-width
  `sqrt(c/a - x₀²)`;
- the product of the following cancellation factors exceeds `2^128`:
  `(2|r|/|Im r|)^(m - 1)` for each nonreal pole `r` of multiplicity `m`, from
  the numerator of the rational part in powers of `u`; and
  `(max(|r|, |s|, h)/|r - s|)^(m + n - 1)`, when that ratio exceeds one, for
  each two poles `r`, `s` of multiplicities `m`, `n` with `m + n > 2`, other than
  a conjugate pair, of which at least one has a logarithm in the antiderivative.
  Here `h` is the vertex half-width, or zero at a repeated zero of the radicand.
  At a repeated zero, the product also includes `(max(1, |r|)/|r|)^(m - 1)`
  for each pole `r` of multiplicity `m > 1` outside the branch's range.
  This accounts for subtracting the primitive's value at `u = 0` to match
  the branches.

At a repeated zero, the exact one-sided limits of the integrand must agree
even when neither reduced branch has a pole there.

Other radicands and integrands raise `NotImplementedError`, which
`catch_errors=true` turns into an unevaluated integral.

```julia
integrate(1 / sqrt(x^2 + 1), x, RischMethod())
integrate(sqrt(x^2 - 2x + 1), x, RischMethod())
integrate(1 / sqrt(x^2 - 1), x, RischMethod())              # returns ∫(1 / sqrt(x^2 - 1), x)
integrate(1 / (x + sqrt(x^2 + 1) - 2), x, RischMethod())    # pole at x = 3/4, returns ∫(…, x)
integrate(1 / (1 + sqrt(x^2 + 1 // big(10)^30)), x, RischMethod())  # pole at u ≈ -5e-31, returns ∫(…, x)
```

A radicand without real zeros applies the substitution on the whole real
line. A radicand with a repeated zero uses the absolute value of a linear
factor, with the integration constants matched at the zero.

Conjugate residues are combined into real logarithms and one arctangent per
pole, centered at that pole. The `max_radical_residue_degree` limit applies
to the transformed rational function as for linear radicands.

For a radicand without real zeros, the antiderivative evaluates the Euler
parameter from the exact center and vertex height. It uses the rationalized
form below the center and evaluates the difference from the vertex parameter
separately near the center. Primitives with logarithms or arctangents are set
to zero at the vertex.

For a radicand with a repeated zero, the antiderivative selects the left or
right branch at `u = x - x₀`, sets both the rational part and any logarithms
or arctangents to zero at `u = 0` so the two branches match continuously with
their common derivative at `x₀`, and evaluates the active branch with the same
adaptive enclosure evaluator.

In both cases, when the integrand vanishes at the vertex or repeated zero, its
exact multiplicity helps bound the primitive nearby. The evaluator uses the
exact coefficients and increases the precision of the enclosures for the full
primitive and its derivative before returning a value at the active `BigFloat`
precision. It raises an evaluation error if it cannot certify the requested
accuracy within 16,384 extra bits.

Distinct radicands and powers with denominators other than two are outside
these substitutions.

### Radicals of Polynomials of Degree 3 or More

`RischMethod` integrates many elementary integrands that contain a radical of
one polynomial of degree 3 or more. The handler runs only after the existing
linear and quadratic radical methods decline the integrand, so a direct
quadratic integrand such as `1/sqrt(1 - x^2)` is still declined.

The reductions include a monomial substitution `u = x^k` when the integrand is
`x^(k-1)` times a function of `x^k`, Chebyshev binomial substitutions, a
linear-factor substitution `t = y / L`, Hermite reduction of a square-root
integrand with a repeated pole, and algebraic logarithmic or arctangent
primitives. At sampled real points the primitive must be finite and its
derivative must match the integrand.

```julia
integrate(x / sqrt(1 - x^4), x, RischMethod())
integrate(1 / (sqrt(1 - x^3) * x), x, RischMethod())
integrate(x / sqrt(-71 - 96x + 10x^2 + x^4), x, RischMethod())
```

Non-elementary algebraic integrals, cube roots of quadratics, and radicals of
distinct radicands remain unsupported. The search is limited to radicand
degrees up to 24. It samples a fixed grid from `-2.2` to `4.6`, including zero
when the integrand is finite there, and also checks rational radicand roots.
Real domains that miss the grid can be declined.

### Exponential Functions
```julia
integrate(exp(x), x)            # exp(x)
integrate(x*exp(x), x)          # -exp(x) + x*exp(x)
integrate(exp(x^2)*x, x)        # (1/2)*exp(x^2)
```

### Logarithmic Functions
```julia
integrate(log(x), x)            # -x + x*log(x)
integrate(1/(x*log(x)), x)      # log(log(x))
integrate(log(x)^2, x)          # x*log(x)^2 - 2*x*log(x) + 2*x
```

### Trigonometric Functions
```julia
integrate(sin(x), x)            # Transformed to exponential form
integrate(cos(x), x)            # Transformed to exponential form  
integrate(tan(x), x)            # Uses differential field extension
```

## Exact algebraic coefficients

Rational integrals can have exact algebraic coefficients. The Risch frontend
returns quadratic coefficients as reduced radicals, such as `(2//7)*sqrt(3)`
for `sqrt(12//49)`. For degree three and above, results contain the exact root:

- `algebraic_real(r)` and `algebraic_imag(r)` are the real and imaginary parts of
  a root `r`. They appear when a rational integrand such as `1/(x^3 - 2)` has
  poles of degree three or above.
- `Root(r)` is a symbolic placeholder that has no numerical value. It appears in
  integrals over exponentials, logarithms and tangents, such as
  `1/(x*(log(x)^3 - 3*log(x) + 1))`.

```julia
integrate(1/(x^2 - 2), x, RischMethod())
# (1//4)*log(sqrt(2) - x)*sqrt(2) - (1//4)*log(sqrt(2) + x)*sqrt(2)
```

This real logarithmic form applies for `-sqrt(2) < x < sqrt(2)`. Use
`log(abs(argument))` for a real antiderivative on other intervals that exclude
the poles.

SymbolicUtils 4.49 and later preserve exact radicals during simplification.
To verify an antiderivative when conjugate factors survive simplification,
evaluate the derivative residual at sample points or compare with an expected
expression using `isequal`.

When exponential or trigonometric arguments are rational multiples, Risch can
represent them with a shared generator. The numerator and denominator of each
reduced ratio must have magnitude at most 64, including after a generator is
refined. A larger order leaves the integral unevaluated with `catch_errors=true`
and raises `NotImplementedError` in strict mode. Risch uses the exact binary
values of floating-point coefficients when computing these ratios.

For a shared tangent generator, a primitive consisting of a trigonometric
polynomial and supported logarithms can vanish term by term at the origin.
For example, the antiderivative of `tan(x) + tan(2x)` uses
real logarithms of `abs(cos(x))` and `abs(cos(2x))`. Near zero it uses `log1p`
to preserve small values. The primitive of `sin(x) + sin(2x)` uses squared sines
for the same reason.

Other primitives use the general tower substitution. Precision can still be
lost when terms cancel or when differences of nearby primitive values are taken
far from a zero. Squared sines and tangents can lose precision or underflow in
the subnormal range before the coefficient scales them.

`RischMethod` also supports `acot`. Julia defines `acot(x)` as `atan(1/x)`,
which jumps at zero. Antiderivatives involving `acot` are valid on intervals
where its argument does not cross zero; integration constants can be chosen
independently on either side. For `acot(x)`, a continuous antiderivative is
`x*acot(x) + log(1 + x^2)/2`, with unequal one-sided derivatives at zero.

## Limitations

For plain-symbol integration, exact coefficient conversion and log-exp simplification
reach symbolic operators through array indices and record fields. Dependent calls
and their projections are opaque to coefficient conversion. Log-exp simplification
can also collapse type-preserving inverse pairs in unprojected scalar dependent-call
arguments, including inside scalar arithmetic and nested scalar dependent calls,
while leaving discontinuous operations such as `floor` and scaled-log powers such as
`exp(2 * log(t))` opaque. For example, `log(exp(t))` can collapse for `t::Float64`
on its usual real domain. Non-symbol integration coordinates stay opaque and external
`SymbolicUtils.Operator` terms in coordinates are matched by identity.

Callback coordinates and the integrand atoms that must match them are compared by
structure. Annotations (metadata) are ignored on built-in array reads such as
`getindex`, on plain symbolic callback calls, and on arithmetic or elementary functions
of their arguments, because the generated code does not depend on them. This covers an
annotation on the root read itself, as in `cb(t)[1]` against a labelled `cb(t)[1]`, and
an annotation on a leaf inside a callback argument. Any other operation, including a
registered function with its own `function_to_expr` method, can read annotations such as
`Symbolics.VariableDefaultValue` anywhere in its subtree. Annotations in those subtrees
must match, and a mismatch leaves the integral unevaluated.

The Risch method, following Bronstein's book, does not handle:

- **General algebraic functions**: Cube roots of quadratics, radicals of distinct radicands, and non-elementary algebraic integrals remain unsupported. Many elementary radicals of one polynomial of degree 3 or more are integrated as described above.
- **Non-elementary functions**: Functions without elementary antiderivatives
- **Special functions**: Bessel functions, hypergeometric functions, etc.
- **Two-argument `atan(u, v)`**: Supported when `v` is exactly one (`1` or
  `1.0`), or when the method can prove that `atan(u, v)` has the derivative of
  `atan(u)`: either `v == -u^2`, or `u*(1 - v)/(v + u^2)` is free of the
  integration variable, as in `atan(x, x*(1 - x)/(1 + x))`. The proof is exact
  polynomial arithmetic in which every function call and parameter is an
  independent unknown, so `u` and `v` must spell shared functions alike: with
  `u = exp(x)`, `v = -exp(x)^2` is accepted and `v = -exp(2x)` is not. It drops
  `abs` only around a positive number plus even powers with positive
  coefficients, such as `abs(1 + x^2)`. Atoms containing opaque or custom
  callable operators whose dependence on the integration variable cannot be
  proven from their arguments are declined, while ordinary symbolic callbacks
  such as `cb(a)` remain supported when their arguments are independent of the
  integration variable. Any other call is declined, including `atan(x, 2)`.

For these cases, the algorithm will:
- Return unevaluated integrals if `catch_errors=true`
- Throw appropriate exceptions if `catch_errors=false`

Closed forms with logarithms and arctangents can lose precision to cancellation
when poles are very close together compared with the evaluation point, and
evaluating with higher precision recovers it.

## Performance Considerations

### When to Use Different Options

- **Research/verification**: `catch_errors=false` for strict algorithmic behavior
- **Production applications**: `catch_errors=true` for robust operation
- **Complex logarithms**: `use_algebraic_closure=true` requests logarithmic
  forms instead of arctangent terms (see the example above)

### Complexity
- **Polynomial functions**: O(n) where n is degree
- **Rational functions**: Depends on degree and factorization complexity
- **Transcendental functions**: Exponential in tower height

## Examples

### Basic Usage
```julia
@variables x

# Simple cases
integrate(x^3, x, RischMethod())                    # (1//4)*(x^4)
integrate(1/x, x, RischMethod())                    # log(x)
integrate(exp(x), x, RischMethod())                 # exp(x)
```

### Advanced Cases
```julia
# Complex rational function with arctangent
f = (3*x - 4*x^2 + 3*x^3)/(1 + x^2)
integrate(f, x, RischMethod())  # -4x + 4atan(x) + (3//2)*(x^2)

# Integration by parts
integrate(log(x), x, RischMethod())  # -x + x*log(x)

# Nested transcendental functions
integrate(1/(x*log(x)), x, RischMethod())  # log(log(x))
```

### Method Configuration
```julia
# For research (strict error handling)
research_risch = RischMethod(catch_errors=false)

# For production (graceful error handling)
production_risch = RischMethod(catch_errors=true)
```

## Algorithm References

The implementation follows:

- **Manuel Bronstein**: "Symbolic Integration I: Transcendental Functions", 2nd ed., Springer 2005
- **Chapter 1**: General algorithms (polynomial operations, resultants)
- **Chapter 2**: Rational function integration
- **Chapters 5-6**: Transcendental function integration (Risch algorithm)
- **Additional chapters**: Parametric problems, coupled systems

This provides a complete, reference implementation of the Risch algorithm for elementary function integration.


# Rational Function Integration with Risch algorithm

SymbolicIntegration.jl implements the complete algorithm for integrating rational functions based on Bronstein's book Chapter 2.

## Theory

A rational function is a quotient of polynomials:
```
f(x) = P(x)/Q(x)
```

The integration algorithm consists of three main steps:

1. **Hermite Reduction**: Reduces the rational function to a simpler form
2. **Logarithmic Part**: Finds the logarithmic terms using the Rothstein-Trager method
3. **Polynomial Part**: Integrates any remaining polynomial terms

## Examples

### Simple Rational Functions

```julia
using SymbolicIntegration, Symbolics
@variables x

# Linear over linear  
integrate((2*x + 3)/(x + 1), x)  # 2*x + log(1 + x)

# Quadratic denominators
integrate(1/(x^2 + 1), x)        # atan(x)
integrate(x/(x^2 + 1), x)        # (1//2)*log(1 + x^2)
```

### Partial Fractions

The algorithm automatically handles partial fraction decomposition:

```julia
# This gets decomposed into simpler fractions
f = (x^3 + x^2 + x + 2)//(x^4 + 3*x^2 + 2)
integrate(f, x)  # (1//2)*log(2 + x^2) + atan(x)
```

### Complex Cases

For cases involving complex roots, the algorithm uses the Rothstein-Trager method:

```julia
# Denominator has complex roots
f = (3*x - 4*x^2 + 3*x^3)/(1 + x^2)
integrate(f, x)  # -4*x + (3//2)*x^2 + 4*atan(x)
```

## Algorithm Details

### Hermite Reduction

```julia
# The HermiteReduce function is available for direct use
using SymbolicIntegration
R, x = polynomial_ring(QQ, "x")
A = 3*x^2 + 2*x + 1
D = x^3 + x^2 + x + 1
g, h = HermiteReduce(A, D)
```

### Rothstein-Trager Method

For finding logarithmic parts:

```julia
# IntRationalLogPart implements the Rothstein-Trager algorithm
log_terms = IntRationalLogPart(A, D)
```

## Limitations

- The rational function algorithm takes a rational integrand in its integration variable
- Results are exact symbolic expressions
- Performance may vary for very large polynomials





# Transcendental Function Integration with Risch algorithm

SymbolicIntegration.jl implements the Risch algorithm for integrating elementary transcendental functions.

## Supported Functions

### Exponential Functions

```julia
using SymbolicIntegration, Symbolics
@variables x

integrate(exp(x), x)        # exp(x)
integrate(exp(2*x), x)      # (1//2)*exp(2*x)
integrate(x*exp(x), x)      # -exp(x) + x*exp(x)
```

### Logarithmic Functions

```julia
integrate(log(x), x)        # -x + x*log(x)
integrate(1/(x*log(x)), x)  # log(log(x))
integrate(log(x)^2, x)      # x*log(x)^2 - 2*x*log(x) + 2*x
```

### Trigonometric Functions

Basic trigonometric functions are transformed to exponential form:

```julia
integrate(sin(x), x)   # Transformed via half-angle formulas
integrate(cos(x), x)   # Transformed via half-angle formulas  
integrate(tan(x), x)   # Uses differential field extension
```

### Hyperbolic Functions

Hyperbolic functions are transformed to exponential form:

```julia
integrate(sinh(x), x)  # Equivalent to (exp(x) - exp(-x))/2
integrate(cosh(x), x)  # Equivalent to (exp(x) + exp(-x))/2
integrate(tanh(x), x)  # Transformed to exponential form
```

## Algorithm: The Risch Method

The Risch algorithm builds a tower of differential fields to handle transcendental extensions systematically.

### Differential Field Tower

For an integrand like `exp(x^2) * log(x)`, the algorithm constructs:

1. Base field: `ℚ(x)` with derivation `d/dx`
2. First extension: `ℚ(x, log(x))` with `D(log(x)) = 1/x`
3. Second extension: `ℚ(x, log(x), exp(x^2))` with `D(exp(x^2)) = 2*x*exp(x^2)`

### Integration Steps

1. **Field Tower Construction**: Build the appropriate differential field tower
2. **Canonical Form**: Transform the integrand to canonical form in the tower
3. **Residue Computation**: Apply the Risch algorithm recursively
4. **Result Assembly**: Convert back to symbolic form

## Implementation Details

### Function Transformations

The algorithm transforms complex functions to simpler forms:

- Trigonometric functions → Half-angle formulas with `tan(x/2)`
- Hyperbolic functions → Exponential expressions
- Inverse functions → Differential field extensions

### Example: sin(x) Integration

```julia
# sin(x) is transformed to:
# 2*tan(x/2) / (1 + tan(x/2)^2)
# Then integrated using the Risch algorithm
```

## Advanced Usage

### Direct Algorithm Access

You can access the lower-level algorithms directly:

```julia
# Use the Risch algorithm directly
using SymbolicIntegration
# ... (advanced example would go here)
```

### Custom Derivations

```julia
# Create custom differential field extensions
# ... (advanced example would go here)  
```

## Limitations

- Algebraic coverage includes the linear and quadratic substitutions described above, and many elementary radicals of one polynomial of degree 3 or more
- Some complex trigonometric cases may not be handled
- Non-elementary integrals return unevaluated forms
