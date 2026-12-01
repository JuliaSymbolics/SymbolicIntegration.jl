# ---------------------------------------------------------------------------
# Per-call state (SymPy #10450, #10449: concurrent integrate calls). The steps keep flags and counters for the
# call in progress: a substitution not re-entered (RECIPROCAL, ATAN_SUBST, …), nesting depths (RISCH_DEPTH,
# USUB_DEPTH, …), signals read by an outer step (PR_ROOTSUM, HALF_ANGLE_FORMS, NEG_LOG_DROPPED). They were
# module-level Refs, shared by every task: two calls
# on different threads could skip each other's steps or answer checks. They are fields of one `CallState`, made by
# the outermost `risch_integrate` and held in a ScopedValue for its dynamic extent; each name is a `StateField`,
# read and written as before (`RISCH_DEPTH[] += 1`). Outside any call (an internal function run directly, as in
# the tests) a module-level state stands in, as the Refs did.
# The settings HYP_ANSWERS and CONJ_CHECK stay module-level Refs: they are set by the user, not by a call. The
# moduli HYP_MOD and HYP_NF stay Refs too, under a lock (hyperelliptic.jl: they are read in every operation).
# ---------------------------------------------------------------------------
mutable struct CallState
    opaque_const_radicals::Bool
    const_scaling::Bool
    reciprocal::Bool
    pxparts::Bool
    xparts::Int                  # step XP: deg P + 1 of the P being integrated by parts (0: none)
    tower_radical::Bool
    ec_active::Bool
    half_angle_forms::Int
    usub_depth::Int
    nested_subst::Bool
    pair_subst::Int
    outer_check::Bool
    expr_retry::Bool
    mn_active::Bool
    pr_defer::Bool
    pr_outer::Bool
    pr_rootsum::Bool
    risch_depth::Int
    linear_shift::Bool
    ci_check::Bool
    ek_active::Bool
    neg_log_dropped::Int
    bn_shifted::Bool
    atan_subst::Bool
    parts::Bool
    ah_active::Bool
    imag_param::Bool
    erf_depth::Int
    sum_split::Int
    br_stage::Int                # step BR: 0 not begun, 1 first attempt (BR off), 2 the retry (BR on)
    br_seen::Bool                # step BR: the first attempt met a quartic that step BR would take
    xa_active::Bool              # step XA: x^(r + L) split as x^r x^L
    gu_active::Bool              # step GU: u = x/√R for an even quartic R
    kp_active::Bool              # step XK, every occurrence: (c V)^s = κ V^s, κ a symbol
    qs_active::Bool              # step QS: 1/Q, Q quadratic, split over its roots
    tz_active::Bool              # step TZ: sin, cos of a + b log(c xⁿ), b n = i r, as powers of x
    se_active::Bool              # step SE: a parameter p with √p in f as s², √p = s
    lv_active::Bool              # step LV: u = p + q x for a linear p + q x with parameters in f
    tn_active::Bool              # step TN: w = p + q tan L for a symbolic power (p + q tan L)ᵐ
    lk_active::Bool              # step LK: A + B log(c Π Vⱼ^kⱼ) = K + B Σ kⱼ log Vⱼ, K a symbol
    ne_active::Bool              # step NE: u = d + e x + f √R, f² c = e²
    px_active::Bool              # step PX: residues polynomial in x over e^(η x): Li_{j+1}(θ/r) terms
    atanh_subst::Bool            # step HT: atanh(u), acoth(u) by u = tanh t, coth t
    lg_mobius::Bool              # step LG: w = (p x + q)/(r x + s), the argument of the logarithm
    wide_consts::Bool            # the retry with MAX_CONSTS_WIDE constants, after step LK has failed
    sq_active::Bool              # step SQ: w = √(a + b A), A = log, asin, acos, asinh, acosh, W
    an_active::Bool              # step AN: the arguments of exp, sin, cos, b^u normalized
    deadline::UInt64             # `timeout`: time_ns() from which the call throws TimedOut (typemax: none)
    limit::Float64               # the timeout itself, for the TimedOut message
end
CallState() = CallState(false, false, false, false, 0, false, false, 0, 0, false, 0, false, false, false, false, false,
                        false, 0, false, false, false, 0, false, false, false, false, false, 0, 0, 0, false, false, false, false, false, false, false, false, false, false, false, false, false, false, false, false, false, typemax(UInt64), Inf)

const CALL_STATE = Base.ScopedValues.ScopedValue{Union{Nothing,CallState}}(nothing)
const DIRECT_STATE = CallState()                         # outside any risch_integrate call
@inline call_state() = (s = CALL_STATE[]; s === nothing ? DIRECT_STATE : s)
# run g() with a fresh state, unless a call is already in progress
in_call_state(g) = CALL_STATE[] === nothing ? Base.ScopedValues.with(g, CALL_STATE => CallState()) : g()

struct StateField{F} end
@inline Base.getindex(::StateField{F}) where {F} = getfield(call_state(), F)
@inline Base.setindex!(::StateField{F}, v) where {F} = (setproperty!(call_state(), F, v); v)

const OPAQUE_CONST_RADICALS = StateField{:opaque_const_radicals}()
const CONST_SCALING = StateField{:const_scaling}()
const RECIPROCAL = StateField{:reciprocal}()
const PXPARTS = StateField{:pxparts}()
const XPARTS = StateField{:xparts}()
const TOWER_RADICAL = StateField{:tower_radical}()
const EC_ACTIVE = StateField{:ec_active}()
const HALF_ANGLE_FORMS = StateField{:half_angle_forms}()
const USUB_DEPTH = StateField{:usub_depth}()
const NESTED_SUBST = StateField{:nested_subst}()
const PAIR_SUBST = StateField{:pair_subst}()
const OUTER_CHECK = StateField{:outer_check}()
const EXPR_RETRY = StateField{:expr_retry}()
const MN_ACTIVE = StateField{:mn_active}()
const PR_DEFER = StateField{:pr_defer}()
const PR_OUTER = StateField{:pr_outer}()
const PR_ROOTSUM = StateField{:pr_rootsum}()
const RISCH_DEPTH = StateField{:risch_depth}()
const LINEAR_SHIFT = StateField{:linear_shift}()
const CI_CHECK = StateField{:ci_check}()
const EK_ACTIVE = StateField{:ek_active}()
const XA_ACTIVE = StateField{:xa_active}()
const GU_ACTIVE = StateField{:gu_active}()
const KP_ACTIVE = StateField{:kp_active}()
const QS_ACTIVE = StateField{:qs_active}()
const TZ_ACTIVE = StateField{:tz_active}()
const SE_ACTIVE = StateField{:se_active}()
const LV_ACTIVE = StateField{:lv_active}()
const TN_ACTIVE = StateField{:tn_active}()
const LK_ACTIVE = StateField{:lk_active}()
const PX_ACTIVE = StateField{:px_active}()
const NEG_LOG_DROPPED = StateField{:neg_log_dropped}()
const BN_SHIFTED = StateField{:bn_shifted}()
const ATAN_SUBST = StateField{:atan_subst}()
const ATANH_SUBST = StateField{:atanh_subst}()
const LG_MOBIUS = StateField{:lg_mobius}()
const WIDE_CONSTS = StateField{:wide_consts}()
const SQ_ACTIVE = StateField{:sq_active}()
const AN_ACTIVE = StateField{:an_active}()

# the deadline of the call in progress (the outermost risch_integrate's `timeout`): a TimedOut past it. Called at
# the entry of every risch_integrate (each step's nested integrals) and in the loops of the Risch structure and the
# substitution searches; one comparison with time_ns() (~20 ns)
@inline function check_deadline()
    s = call_state()
    # (time_ns: monotonic and fine-grained; time() on Windows advances in ticks of ~16 ms, and timeout = 0 let a fast
    # call finish inside the tick, PR #223's CI)
    s.deadline != typemax(UInt64) && time_ns() >= s.deadline && throw(TimedOut(s.limit))
    nothing
end
const PARTS = StateField{:parts}()
const AH_ACTIVE = StateField{:ah_active}()
const NE_ACTIVE = StateField{:ne_active}()
const IMAG_PARAM = StateField{:imag_param}()
const ERF_DEPTH = StateField{:erf_depth}()
const SUM_SPLIT = StateField{:sum_split}()
const BR_STAGE = StateField{:br_stage}()
const BR_SEEN = StateField{:br_seen}()
