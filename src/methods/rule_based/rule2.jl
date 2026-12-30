"""
Author: Mattia Micheletta Merlin https://mmm3.it/, Date: December 2025 - February 2026


# What is this file
This is a julia implementation of rule matching, an algorithm to decide whether
an input expression matches a certain rule, and modify it in the affermative case.

For example to decide if the input expression `t^2 + 1` matches the rule
`(~x)^(~m) + ~a` (Yes it does with matches :a => 1, :m => 2, :x => t).
Read https://docs.sciml.ai/SymbolicUtils/stable/manual/rewrite/ for more examples.

Another implementation is present in the SymbolicUtils package, but this
one here is much faster (67x faster), covers more cases, and is slightly
tailored to being used in the SymbolicIntegration package.


# Functions defined
- check_expr_r is the recursive function doing all the work and checking the
rule against the expression. It's so long and ugly because it's really important
that is as fast as possible, this can be executed up to hundreds of times for every
rule, and there are thousands of rules to check.
- ceoaa and end_of_tree are helper functions for check_expr_r
- rule2 is a wrapper for check_expr_r that lets you input just the input
expression and the rule, without working about dictionaries.
- rule3 is the wrapper for check_expr_r used in the integrate function, that
already assumes the match ~x => your_integration_var, because all integration
rules are written with the slot ~x as integration var
- compiled_rule_rhs turns the rhs into a callable after the first successful
match and caches it for subsequent bindings.
"""

# TODO rule condition inside the process? leads to faster cycling trough all the rules?
# TODO matches does assignment or mutation? which is faster?
# TODO ~a*(~b*~c) currently will not match a*b*c. a fix is possible
# TODO rules with symbols like ~b * a currently cause error. fix is possible
#      but they are not used in integration rules so i dont care

using Combinatorics: permutations

const SymsType = SymbolicUtils.BasicSymbolic{SymbolicUtils.SymReal}
const MatchDict = Base.ImmutableDict{Symbol, SymsType}
const FAIL_DICT = MatchDict(:_fail, 0)
const op_map = Dict{Symbol, SymsType}(:+ => 0, :* => 1, :^ => 1)

const SPECIAL_RULE_OPERATIONS = Dict(nameof(op) => op for op in SPECIAL_FUNCTION_OPERATIONS)

# Integration rules whose `atanh` pattern may also match `real_atanh`. Each
# entry was audited together with the integral in its right hand side: it
# only uses the derivative of `atanh`, substitutes a new variable, or is the
# direct polylogarithm form. Rules that rewrite `atanh` into `acoth`, into
# plain logarithms, or into an `atanh` of a different argument are absent.
# A primitive that still gains a plain logarithm, `atanh` or `acoth` from a
# recursive integral is declined by `_real_branch_unsafe`.
const REAL_ATANH_AUDITED_RULES = Set(
    [
        "7_3_1_1", "7_3_1_7",
        "7_3_2_1", "7_3_2_5", "7_3_2_7", "7_3_2_9", "7_3_2_13",
        "7_3_2_17", "7_3_2_19", "7_3_2_21",
        "7_3_3_9", "7_3_3_11", "7_3_3_17", "7_3_3_19",
    ]
)

function _expr_contains_symbol(expr, name::Symbol)
    expr === name && return true
    expr isa Expr || return false
    return any(arg -> _expr_contains_symbol(arg, name), expr.args)
end

function _real_atanh_alias_allowed(rule::Pair{Expr, Expr}, identifier)
    identifier !== nothing && return identifier in REAL_ATANH_AUDITED_RULES
    _expr_contains_symbol(rule.first, :atanh) || return false
    idx = findfirst(r -> r === rule, RULES)
    return idx !== nothing && IDENTIFIERS[idx] in REAL_ATANH_AUDITED_RULES
end

function matches_rule_operation(op, name)
    name isa Symbol || return false
    if isdefined(@__MODULE__, name)
        return op === getglobal(@__MODULE__, name)
    end
    expected = get(SPECIAL_RULE_OPERATIONS, name, nothing)
    return expected !== nothing && op === expected
end

function match_isequal(a::MatchDict, b::MatchDict)
    length(a) != length(b) && return false
    for (k, v) in a
        (!haskey(b, k) || !isequal(b[k], v)) && return false
    end
    return true
end

"""
Modify the variable verbose_level to print more or less steps of the matching
process. This is really useful when debugging it

Rule verbose level:
0 - print nothing
1 - print "applying rule ... on expr ..." and if the rule succeeded or not
2 - print also the result of the rewriting before eval
3 - print also every recursive call
4 - print also details of execution like defsolt, permutations, new matches
    and iterations of ceoaa
5 - print also every permutation of the commutative checks (best level)
6 - print also the rewriting of the rhs

"""
# The printdb calls really slow down the matching process (2x slover) (because
# even if verbose_level=0 the $ are evaluated). So after finished debugging
# comment all the printdb calls with this regex:
# `(^[^#f].*printdb.*$)` transformed into `#$1`
# To uncomment them:
# `^#(.*printdb.*$)` transformed into `$1`
# and also the global indentation_zero = length(stacktrace())

# verbose_level::Int = 5
# indentation_zero::Int=0
# function printdb(l::Int, s::String)
#     verbose_level<l && return;
#     indent::String = ""
#     for k in 1:(length(stacktrace()) - indentation_zero - 2)
#         indent*="$(k%10) "
#     end
#     println(indent, s)
# end

"""
check expression recursively
This function is the heart of the matching process, it traverses the tree of the
rule expression recursively until it finishes an returns matches, or it fails and
returns a fail flag

# Arguments
- data::SymsType is a symbolic expression, we need to check if respects the rule
- rule::Expr is the lhs part of the rule
- matches::MatchDict is the dictionary of the matches found so far

# Returns
return value is a ImmutableDict
- if a mismatch is found, FAIL_DICT is returned.
- if no mismatch is found but no new matches either (for example in matching ^2),
  the original matches is returned
- otherwise the dictionary of old + new ones is returned that could look like:
Base.ImmutableDict{Symbol, SymbolicUtils.BasicSymbolicImpl.var"typeof(BasicSymbolicImpl)"{SymReal}}(:x => a, :y => b)

# How it works
The function checks in this order:
((1)) if the rule is a slot, like ~x or ~x::predicate
      proceed with checking in the matches or adding a new one if respects the
      predicate
((2)) if the rule contains a defslot in the arguments,
      like ~!a * ~x or ~!a::iseven * ~x, check first the normal expression (~a * ~x) ((2.1))
      and if fail check the non defslot part ((2.2))
((3)) if the rule contains a segment in the (only) argument, like +(~~x)
      confront operation with data and return match (could be buggy)
((4)) if the rule contains a rational, like 1//2, checks explicitly the numbers
((5)) if the rule is a power, checks all possible ways in which a power can be 
      written (for example 1/smth = smth^-1)
((6)) if rule is a product and data is a division NEIM problem could be ahppening
      so data is transformed to a multiplication
((7)) finally for normal call confronts operation and arguments with data (by 
      calling ceoaa function). If operation of rule is + or *, does commutative
      checks

An `atanh` in a rule also matches `real_atanh`, which has the same derivative,
only when `rule2` or `rule3` passes `real_atanh_alias` for a rule listed in
`REAL_ATANH_AUDITED_RULES`. The right hand side of such a match is built with
`real_atanh` in place of `atanh`.
"""
function check_expr_r(
        data::SymsType, rule::Expr, matches::MatchDict;
        tried = nothing, real_atanh_alias::Bool = false
    )::MatchDict
    #    printdb(3,"Checking $data against $rule, with matches: $(matches...)")
    # rule.head != :call && error("It happened, rule head is not a call") #it should never happen TODO remove
    # ((1)) rule is a slot
    if rule.head == :call && rule.args[1] == :(~)
        return end_of_tree(rule.args[2], data, matches)
    end
    # ((2)) if there is a deflsot in the arguments
    p = findfirst(a -> isa(a, Expr) && a.args[1] == :~ && isa(a.args[2], Expr) && a.args[2].args[1] == :!, rule.args[2:end])
    if p !== nothing
        # ((2.1)) build rule expr without defslot and check it
        tmp = rule.args[2:end]; tmp[p] = :(~$(rule.args[p + 1].args[2].args[2]))
        newr = Expr(:call, rule.args[1], tmp...)
        #        printdb(4, "$(rule.args[p+1]) deflost detected. first trying normal match")
        rdict = check_expr_r(data, newr, matches; tried = tried, real_atanh_alias = real_atanh_alias)
        rdict !== FAIL_DICT && return rdict::MatchDict
        #        printdb(4, "defslot normal match failed, trying modified one")
        # ((2.2)) if no normal match, check only the non-defslot part of the rule
        if length(tmp) == 2 # if defslot + other + nothing else
            tmp = rule.args[2:end]
            deleteat!(tmp, p)
            tmp = tmp[1]
        else
            tmp = copy(rule)
            deleteat!(tmp.args, p + 1)
        end

        rdict = check_expr_r(data, tmp, matches; tried = tried, real_atanh_alias = real_atanh_alias) # this possibly contains more stuff than matches

        rdict !== FAIL_DICT && return end_of_tree(rule.args[p + 1].args[2].args[2], get(op_map, rule.args[1], -1), rdict)
        #        printdb(4, "defslot failed also with the modified match :(")
        return FAIL_DICT::MatchDict
        # ((3)) if there is a segment in the (only) argument
    elseif length(rule.args) == 2 && isa(rule.args[2], Expr) && rule.args[2].args[1] == :~ && isa(rule.args[2].args[2], Expr) && rule.args[2].args[2].args[1] == :~
        # check operations
        !iscall(data) && return FAIL_DICT::MatchDict
        matches_rule_operation(operation(data), rule.args[1]) || return FAIL_DICT::MatchDict
        # return the whole data (not only vector of arguments as in rule1)
        return MatchDict(matches, rule.args[2].args[2].args[2], data)::MatchDict
    end

    # ((4)) rational is a special case, in the integration rules is present only in between numbers, like 1//2
    if (rule.args[1] == ://) && isa(SymbolicUtils.unwrap_const(data), Rational)
        r = SymbolicUtils.unwrap_const(data)
        r.num == rule.args[2] && r.den == rule.args[3] && return matches::MatchDict
        return FAIL_DICT::MatchDict
    end

    !iscall(data) && return FAIL_DICT::MatchDict # :):):)

    arg_data = arguments(data); arg_rule = rule.args[2:end]

    # ((5))
    if rule.args[1] === :^
        # try first normal checks
        if (operation(data) === ^)
            rdict = ceoaa(arg_data, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)
            rdict !== FAIL_DICT && return rdict::MatchDict
        end
        # try building frankestein arg_data (f.a.d.), a matemathically equivalent but in different form
        fad = SymsType[]
        is1divsmth = (operation(data) === /) && symbolic_isone(arg_data[1])
        if is1divsmth && iscall(arg_data[2]) && (operation(arg_data[2]) === ^)
            # if data is of the alternative form 1/(...)^(...)
            push!(fad, arguments(arg_data[2])[1], -1 * arguments(arg_data[2])[2])
        elseif is1divsmth && iscall(arg_data[2]) && (operation(arg_data[2]) === sqrt)
            # if data is of the alternative form 1/sqrt(...), it might match with exponent -1//2
            push!(fad, arguments(arg_data[2])[1], -1 // 2)
        elseif is1divsmth && iscall(arg_data[2]) && (operation(arg_data[2]) === exp)
            # if data is of the alternative form 1/exp(...), it might match ℯ ^ -...
            push!(fad, ℯ, -1 * arguments(arg_data[2])[1])
        elseif is1divsmth
            # if data is of the alternative form 1/(...), it might match with exponent = -1
            push!(fad, arg_data[2], -1)
        elseif (operation(data) === ^) && iscall(arg_data[1]) && (operation(arg_data[1]) === /) && symbolic_isone(arguments(arg_data[1])[1])
            # if data is of the alternative form (1/...)^(...)
            push!(fad, arguments(arg_data[1])[2], -1 * arg_data[2])
        elseif operation(data) === exp
            # if data is a exp call, it might match with base e
            push!(fad, ℯ, arg_data[1])
        elseif operation(data) === sqrt
            # if data is a sqrt call, it might match with exponent 1//2
            push!(fad, arg_data[1], 1 // 2)
        else
            return FAIL_DICT::MatchDict
        end

        return ceoaa(fad, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)::MatchDict
    elseif rule.args[1] === :sqrt
        if (operation(data) === sqrt)
            tocheck = arg_data # normal checks
        elseif (operation(data) === ^) && (unwrap_const(arg_data[2]) === 1 // 2)
            tocheck = arg_data[1]
        else
            return FAIL_DICT::MatchDict
        end
        return ceoaa(tocheck, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)::MatchDict
    elseif rule.args[1] === :exp
        if (operation(data) === exp)
            tocheck = arg_data # normal checks
        elseif (operation(data) === ^) && (unwrap_const(arg_data[1]) === ℯ)
            tocheck = arg_data[2]
        else
            return FAIL_DICT::MatchDict
        end
        return ceoaa(tocheck, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)::MatchDict
    end

    neim_pass = false
    # ((6)) gimmick to make Neim work in some cases: if data is a division
    # transform it to a multiplication (the final solution would be remove
    # divisions form rules) if the rule is a product, at least one of the
    # factors is a power, and data is a division
    if (rule.args[1] === :*) && any(x -> (isa(x, Expr) && x.head === :call && x.args[1] === :^), arg_rule) && (operation(data) === /)
        neim_pass = true
        n = arguments(data)[1]; d = arguments(data)[2]
        # then push the denominator of data up with negative power
        sostituto = SymsType[]
        if iscall(d) && (operation(d) == ^)
            push!(sostituto, arguments(d)[1]^(-arguments(d)[2]))
        elseif iscall(d) && (operation(d) === *)
            # push!(sostituto, map(x->x^-1,arguments(d))...)
            for factor in arguments(d)
                push!(sostituto, _reciprocal(factor))
            end
        else
            push!(sostituto, _reciprocal(d))
        end
        new_arg_data = SymsType[]
        if iscall(n)
            if operation(n) === *
                append!(new_arg_data, arguments(n))
            else
                push!(new_arg_data, n)
            end
        elseif SymbolicUtils.unwrap_const(n) !== 1
            push!(new_arg_data, n)
            # else dont push anything bc *1 gets canceled
        end
        append!(new_arg_data, sostituto)
        arg_data = new_arg_data
        #        printdb(4,"Applying neim trick, new arg_data is $arg_data")
    end

    if rule.args[1] === :atanh && operation(data) === real_atanh
        real_atanh_alias || return FAIL_DICT::MatchDict
        matches = MatchDict(matches, :_real_atanh, data)
    elseif !neim_pass && !matches_rule_operation(operation(data), rule.args[1])
        return FAIL_DICT::MatchDict
    end
    if neim_pass && length(arg_data) > length(arg_rule) && length(arg_rule) == 2
        s1 = _is_bare_slot(arg_rule[1])
        s2 = _is_bare_slot(arg_rule[2])
        if s1 != s2
            slot_rule, other_rule = s1 ? (arg_rule[1], arg_rule[2]) : (arg_rule[2], arg_rule[1])
            return _match_quotient_as_product(
                arguments(data)[1], arguments(data)[2], slot_rule, other_rule, matches;
                tried = tried, real_atanh_alias = real_atanh_alias
            )
        end
    end
    if (rule.args[1] === :* || rule.args[1] === :+) && length(arg_data) > length(arg_rule)
        # Bind the whole constant of a product such as -sqrt(2)*x or a sum such as 2 - sqrt(2) + x^2.
        constants = SymsType[]
        others = SymsType[]
        for arg in arg_data
            push!(is_constant(arg) ? constants : others, arg)
        end
        length(others) + 1 == length(arg_rule) || return FAIL_DICT
        pushfirst!(others, reduce(operation(data) === (+) ? (+) : (*), constants))
        arg_data = others
    end
    length(arg_data) == length(arg_rule) || return FAIL_DICT

    # ((7))
    if (rule.args[1] === :+) || (rule.args[1] === :*)
        # commutative checks
        for perm_arg_data in permutations(arg_data) # is the same if done on arg_rule right?
            #            printdb(5,"trying this permutation $perm_arg_data")
            matches_this_perm = ceoaa(perm_arg_data, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)
            # a binding that a previous condition already rejected is not retried
            already = tried !== nothing && any(m -> match_isequal(matches_this_perm, m), tried)
            if matches_this_perm !== FAIL_DICT && !already
                return matches_this_perm::MatchDict
            end
            # else try with next perm
        end
        # if all perm failed
        return FAIL_DICT::MatchDict
    end
    # normal checks
    return ceoaa(arg_data, arg_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)::MatchDict
end

"""
Reciprocal of a symbolic expression. An integer constant becomes an exact
rational, because `Int^-1` throws a `DomainError`.
"""
function _reciprocal(f)
    c = SymbolicUtils.unwrap_const(f)
    c isa Integer && return SymbolicUtils.Const{SymbolicUtils.SymReal}(1 // c)
    return f^-1
end

"""
Return `true` when `r` is a single-argument pattern slot `~name` (or `~name::pred`),
excluding segment slots (`~~name`) and default slots (`~!name`).
"""
function _is_bare_slot(r)
    return isa(r, Expr) && r.head === :call && r.args[1] === :~ &&
        !(isa(r.args[2], Expr) && r.args[2].head === :call && (r.args[2].args[1] === :~ || r.args[2].args[1] === :!))
end

"""
Multiply all elements of `factors` except the one at index `skip`, returning `nothing`
when no factors remain.
"""
function _product_excluding(factors, skip::Int)
    acc = nothing
    for i in eachindex(factors)
        i == skip && continue
        acc = acc === nothing ? factors[i] : acc * factors[i]
    end
    return acc
end

"""
Form the symbolic quotient `num / den`, treating `nothing` as multiplicative identity `1`
and avoiding `Int / Int` float conversion.
"""
function _symbolic_quotient(num, den)::SymsType
    if den === nothing
        return num === nothing ? SymbolicUtils.Const{SymbolicUtils.SymReal}(1) : num
    elseif num === nothing
        return _reciprocal(den)
    end
    num_c = SymbolicUtils.unwrap_const(num)
    den_c = SymbolicUtils.unwrap_const(den)
    if num_c isa Union{Integer, Rational} && den_c isa Union{Integer, Rational}
        return SymbolicUtils.Const{SymbolicUtils.SymReal}(num_c ⨸ den_c)
    end
    q = num / den
    return q isa SymsType ? q : SymbolicUtils.Const{SymbolicUtils.SymReal}(q)
end

"""
Match a symbolic quotient `n / d` against a binary product pattern `slot_rule * other_rule`
by assigning `other_rule` to one numerator factor or reciprocal denominator factor and
binding the remaining quotient to `slot_rule`. When `:x` is bound in `matches`, the
remaining quotient must be free of that integration variable; when that variable is real-typed
(`symtype(x) <: Real`), remainders whose `symtype` is not `<: Real` are declined so downstream
real-typed rules do not receive abstract `Number` or complex coefficients.
"""
function _match_quotient_as_product(
        n::SymsType, d::SymsType, slot_rule::Expr, other_rule, matches::MatchDict;
        tried = nothing, real_atanh_alias::Bool = false
    )::MatchDict
    has_x = haskey(matches, :x)
    x_var = has_x ? matches[:x] : nothing
    n_factors = if iscall(n) && operation(n) === *
        arguments(n)
    elseif symbolic_isone(n)
        SymsType[]
    else
        SymsType[n]
    end
    d_factors = if iscall(d) && operation(d) === *
        arguments(d)
    else
        SymsType[d]
    end

    if !(has_x && contains_var(d, x_var))
        for i in eachindex(n_factors)
            m1 = check_expr_r(n_factors[i], other_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)
            m1 === FAIL_DICT && continue
            rem = _symbolic_quotient(_product_excluding(n_factors, i), d)
            has_x && contains_var(rem, x_var) && continue
            has_x && SymbolicUtils.symtype(x_var) <: Real && !(SymbolicUtils.symtype(rem) <: Real) && continue
            m2 = end_of_tree(slot_rule.args[2], rem, m1)
            m2 === FAIL_DICT && continue
            already = tried !== nothing && any(m -> match_isequal(m2, m), tried)
            !already && return m2::MatchDict
        end
    end

    for i in eachindex(d_factors)
        f = d_factors[i]
        inv_f = if iscall(f) && (operation(f) === ^) && !(SymbolicUtils.unwrap_const(arguments(f)[1]) isa Integer)
            arguments(f)[1]^(-arguments(f)[2])
        else
            _reciprocal(f)
        end
        m1 = check_expr_r(inv_f, other_rule, matches; tried = tried, real_atanh_alias = real_atanh_alias)
        m1 === FAIL_DICT && continue
        rem = _symbolic_quotient(symbolic_isone(n) ? nothing : n, _product_excluding(d_factors, i))
        has_x && contains_var(rem, x_var) && continue
        has_x && SymbolicUtils.symtype(x_var) <: Real && !(SymbolicUtils.symtype(rem) <: Real) && continue
        m2 = end_of_tree(slot_rule.args[2], rem, m1)
        m2 === FAIL_DICT && continue
        already = tried !== nothing && any(m -> match_isequal(m2, m), tried)
        !already && return m2::MatchDict
    end

    return FAIL_DICT::MatchDict
end

"""
check expression of all arguments.
This function iterates over arguments of data and rule (both at the same time)
and calls check_expr_r for every couple.

# Arguments
- arg_rule is a vector of Expr or Real
- arg_data is of type ??? TODO maybe SymsType[]
"""
@inline function ceoaa(
        arg_data, arg_rule::Vector{Any}, matches::MatchDict;
        tried = nothing, real_atanh_alias::Bool = false
    )
    #    printdb(4,"ceoaa start <---")
    for (a, b) in zip(arg_data, arg_rule)
        #        printdb(4,"ceoaa iter")
        matches = check_expr_r(a, b, matches; tried = tried, real_atanh_alias = real_atanh_alias)
        #        matches===FAIL_DICT && printdb(4, "ceoaa fail <---")
        matches === FAIL_DICT && return FAIL_DICT::MatchDict
        # else the match has been added (or not added but confirmed)
    end
    #    printdb(4, "ceoaa success <---")
    return matches::MatchDict
end

"""
helper function for when you reach the end of the symbolic tree and you either:
- check that the match is the same as what already matched before
- add the new match
- check the predicate and then add the new match
"""
@inline function end_of_tree(rule_symbol, value_matched, current_dict::MatchDict)
    # a predicate slot ~s::pred is stored under s, so repeated occurrences
    # must agree with the existing binding and satisfy the predicate again
    slot = isa(rule_symbol, Expr) ? rule_symbol.args[1] : rule_symbol
    if haskey(current_dict, slot)
        # check if it matched the same symbolic expression
        !isequal(current_dict[slot], value_matched) && return FAIL_DICT::MatchDict
        if isa(rule_symbol, Expr)
            pred = rule_symbol.args[2]
            !Base.invokelatest(eval(pred), SymbolicUtils.unwrap_const(value_matched)) && return FAIL_DICT
        end
        return current_dict::MatchDict
    else # if never been matched
        # if there is a predicate, rule_symbol is a expression with ::
        if isa(rule_symbol, Expr)
            # check it
            pred = rule_symbol.args[2]
            # printdb(5, "about to check defslot predicate $pred with eval")
            !Base.invokelatest(eval(pred), SymbolicUtils.unwrap_const(value_matched)) && return FAIL_DICT
            # printdb(4, "adding defslot match $slot => $value_matched")
        end
        # if no predicate add match
        # printdb(4, "adding defslot match $rule_symbol => $value_matched to rditct: $(current_dict...)")
        return MatchDict(current_dict, slot, value_matched)::MatchDict
    end
end

# for when the rule contains a symbol, like ℯ
function check_expr_r(
        data::SymsType, rule::Symbol, matches::MatchDict;
        tried = nothing, real_atanh_alias::Bool = false
    )
    #    printdb(3,"Checking $data against ℯ, with matches: $(matches...)")
    if rule == :ℯ
        SymbolicUtils.unwrap_const(data) === ℯ && return matches::MatchDict
        return FAIL_DICT::MatchDict
    end
    # this could also be extended easily to all symbols...
    error("rule is a symbol that is not ℯ")
end
# for when the rule contains a constant, a literal number
function check_expr_r(
        data::SymsType, rule::Real, matches::MatchDict;
        tried = nothing, real_atanh_alias::Bool = false
    )
    #    printdb(3,"Checking $data against the real $rule, with matches: $(matches...)")
    unw = unwrap_const(data)
    if isa(unw, Real)
        unw !== rule && return FAIL_DICT::MatchDict
        return matches::MatchDict
    end
    # else always fail
    return FAIL_DICT::MatchDict
end

const RULE_RHS_CACHE = IdDict{Expr, Function}()
const REAL_ATANH_RULE_RHS_CACHE = IdDict{Expr, Function}()
const RULE_RHS_LOCK = ReentrantLock()

function rule_rhs_slot(matches::MatchDict, slot)
    haskey(matches, slot) || error("No match found for variable $(slot)")
    return SymbolicUtils.unwrap_const(matches[slot])
end

# Operations that are not real-valued on every real interval where
# `real_atanh` is finite. A primitive built through the `real_atanh` alias
# that contains one of them, whether from the rule itself or from a
# recursive integral, is declined in favour of the held integral.
const _REAL_BRANCH_UNSAFE_OPS = (log, log1p, log2, log10, atanh, acoth)

_real_branch_unsafe(expr) = any(op -> contains_op(op, expr), _REAL_BRANCH_UNSAFE_OPS)

_contains_real_atanh(expr) = contains_op(real_atanh, expr)

function _leaf_vars(expr, vars = Set{Any}())
    expr = SymbolicUtils.unwrap(expr)
    if iscall(expr)
        for arg in arguments(expr)
            _leaf_vars(arg, vars)
        end
    elseif SymbolicUtils.issym(expr)
        push!(vars, expr)
    end
    return vars
end

function _op_argument_vars(expr, matches, vars = Set{Any}())
    expr = SymbolicUtils.unwrap(expr)
    iscall(expr) || return vars
    if matches(operation(expr))
        for arg in arguments(expr)
            _leaf_vars(arg, vars)
        end
    end
    for arg in arguments(expr)
        _op_argument_vars(arg, matches, vars)
    end
    return vars
end

_is_real_branch_unsafe_op(op) = any(o -> o === op, _REAL_BRANCH_UNSAFE_OPS)

function _is_monomial(expr)
    expr = SymbolicUtils.unwrap(expr)
    SymbolicUtils.unwrap_const(expr) isa Number && return true
    SymbolicUtils.issym(expr) && return true
    if ispow(expr)
        base, exponent = arguments(expr)
        return _is_monomial(base) && SymbolicUtils.unwrap_const(exponent) isa Number
    end
    return isprod(expr) && all(_is_monomial, arguments(expr))
end

function _branch_unsafe_argument_vars(expr, vars = Set{Any}())
    expr = SymbolicUtils.unwrap(expr)
    iscall(expr) || return vars
    op = operation(expr)
    args = arguments(expr)
    # A logarithm of a monomial is the ordinary primitive of a monomial
    # reciprocal summand. A logarithm of a sum next to `real_atanh` is a
    # fragment of the `log(1 - z^2)` branch instead.
    if !(op === log && length(args) == 1 && _is_monomial(args[1])) &&
            _is_real_branch_unsafe_op(op)
        for arg in args
            _leaf_vars(arg, vars)
        end
    end
    for arg in args
        _branch_unsafe_argument_vars(arg, vars)
    end
    return vars
end

# Whether `real_atanh` occurs together with an operation that is not
# real-valued on its domain, over a shared variable. A logarithm of a
# monomial, from an independent reciprocal summand or a constant factor,
# does not make the primitive branch-unsafe.
function _real_branch_pair_unsafe(expr)
    atanh_vars = _op_argument_vars(expr, op -> op === real_atanh)
    isempty(atanh_vars) && return false
    unsafe_vars = _branch_unsafe_argument_vars(expr)
    return !isempty(intersect(atanh_vars, unsafe_vars))
end

function lower_rule_rhs(rhs::Expr, matches::Symbol, slots, body::Expr; use_real_atanh::Bool = false)
    if rhs.head === :call && rhs.args[1] === :~
        slot = rhs.args[2]
        return get!(slots, slot) do
            name = gensym(slot)
            push!(body.args, :($name = rule_rhs_slot($matches, $(QuoteNode(slot)))))
            name
        end
    end
    lowered = Expr(rhs.head)
    append!(
        lowered.args,
        lower_rule_rhs(arg, matches, slots, body; use_real_atanh = use_real_atanh) for arg in rhs.args
    )
    if rhs.head === :call && rhs.args[1] === :sqrt
        lowered.args[1] = :rubi_sqrt
    end
    return lowered
end

function lower_rule_rhs(rhs::Symbol, matches, slots, body; use_real_atanh::Bool = false)
    return use_real_atanh && rhs === :atanh ? :real_atanh : rhs
end
lower_rule_rhs(rhs::Union{QuoteNode, Real, String}, matches, slots, body; use_real_atanh::Bool = false) = rhs
lower_rule_rhs(::LineNumberNode, matches, slots, body; use_real_atanh::Bool = false) = nothing

function compiled_rule_rhs(rhs::Expr; use_real_atanh::Bool = false)
    cache = use_real_atanh ? REAL_ATANH_RULE_RHS_CACHE : RULE_RHS_CACHE
    return lock(RULE_RHS_LOCK) do
        get!(cache, rhs) do
            matches = gensym(:matches)
            body = Expr(:block)
            # Resolve every slot before evaluating the rule, including untaken branches.
            lowered = lower_rule_rhs(
                rhs, matches, Dict{Symbol, Symbol}(), body; use_real_atanh = use_real_atanh
            )
            push!(body.args, lowered)
            eval(:(($matches::MatchDict) -> $body))
        end
    end
end

function clear_rule_rhs_cache!()
    return lock(RULE_RHS_LOCK) do
        empty!(RULE_RHS_CACHE)
        empty!(REAL_ATANH_RULE_RHS_CACHE)
    end
end

"""
rule2 is a way to do pattern matching alternative to SymbolicUtils.jl

# Arguments
rule: of the form :(e1) => :(e2), where e1 is a Expr representing any
symbolic operation
expr: the input symbolic expression to check
"""
function rule2(
        rule::Pair{Expr, Expr}, expr::SymsType; identifier = nothing
    )::Union{SymsType, Nothing}
    # global indentation_zero = length(stacktrace())
    #    printdb(1, "Applying $rule on $expr")
    alias = _real_atanh_alias_allowed(rule, identifier)
    m = check_expr_r(expr, rule.first, MatchDict(); real_atanh_alias = alias)
    #    m===FAIL_DICT && printdb(1,"Rule failed to match")
    m === FAIL_DICT && return nothing::Nothing
    #    printdb(1,"Rule matched successfully")
    # rule.second==:(~~) && return m # useful for debug
    use_real_atanh = haskey(m, :_real_atanh)
    result = Base.invokelatest(compiled_rule_rhs(rule.second; use_real_atanh = use_real_atanh), m)
    if use_real_atanh && result isa SymsType && _real_branch_unsafe(result)
        return nothing::Nothing
    end
    return result
end

"""
rule3 is a specialized version of rule2, made to work better on integration rules

# Arguments
- rule: of the form :(e1) => :(e2), where e1 is a Expr
representing the inside of the ∫ operation. In this Expr ~x is the 
integration variable. So every rule is written assuming ~x is the integration variable
- integrand: the input integration expression
- integration_var: the input integration variable
"""
function rule3(
        rule::Pair{Expr, Expr}, integrand::SymsType, integration_var::SymsType;
        identifier = nothing
    )::Union{SymsType, Nothing, Declined}
    # global indentation_zero = length(stacktrace())
    #    printdb(1, "Applying $rule on $integrand")
    # a matched binding whose condition fails can still have another valid
    # binding for the same LHS, so retry matching with rejected bindings
    # excluded instead of moving on to the next rule
    alias = _real_atanh_alias_allowed(rule, identifier)
    tried_bindings = MatchDict[]
    for _ in 1:64
        m = check_expr_r(
            integrand, rule.first, MatchDict(:x, integration_var);
            tried = tried_bindings, real_atanh_alias = alias
        )
        #    m===FAIL_DICT && printdb(1,"Rule failed to match")
        m === FAIL_DICT && return nothing::Nothing
        any(t -> match_isequal(m, t), tried_bindings) && return nothing::Nothing
        push!(tried_bindings, m)
        #    printdb(1,"Rule matched successfully")
        # rule.second==:(~~) && return m # useful for debug
        use_real_atanh = haskey(m, :_real_atanh)
        result = Base.invokelatest(compiled_rule_rhs(rule.second; use_real_atanh = use_real_atanh), m)
        result === nothing && continue
        if use_real_atanh && result isa SymsType && _real_branch_unsafe(result)
            continue
        end
        return result
    end
    return nothing::Nothing
end
