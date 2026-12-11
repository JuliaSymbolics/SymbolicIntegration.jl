# to go from rule1 to rule2:
# \((".*?"),\n@rule (∫(.|\n)*?)=>((.|\n)*?: nothing\))
# ($1,\n:($2) => :($4)

# to go from rule2 to rule3:
# :\(∫\((.*), *\(~x\)\) *\)
# :($1)

file_rules = [
    #(* ::Subsection::Closed:: *)
    #(* 1.1.1.1 (a+b x)^m *)
    (
        "1_1_1_1_1",
        :(1 / (~x)) => :(log(~x)),
    )

    (
        "1_1_1_1_2",
        :((~x)^(~!m)) => :(
            !contains_var((~m), (~x)) &&
                !eq((~m), -1) ?
                (~x)^((~m) + 1) ⨸ ((~m) + 1) : nothing
        ),
    )

    (
        "1_1_1_1_3",
        :(1 / ((~a) + (~!b) * (~x))) => :(
            !contains_var((~a), (~b), (~x)) ?
                reciprocal_log((~a) + (~b) * (~x)) ⨸ (~b) : nothing
        ),
    )

    (
        "1_1_1_1_4",
        :(((~!a) + (~!b) * (~x))^(~m)) => :(
            !contains_var((~a), (~b), (~m), (~x)) &&
                !eq((~m), -1) ?
                ((~a) + (~b) * (~x))^((~m) + 1) ⨸ ((~b) * ((~m) + 1)) : nothing
        ),
    )

    # ("1_1_1_1_5",
    # @rule ∫(((~!a) + (~!b)*(~u))^(~m),(~x)) =>
    #     !contains_var((~a), (~b), (~m), (~x)) &&
    #     linear((~u), (~x)) &&
    #     !eq((~u), (~x)) ?
    # 1⨸ext_coeff.((~u), (~x)^ 1)*int_and_subst(((~a) + (~b)*(~x))^(~m),  (~x), (~x), (~u), "1_1_1_1_5") : nothing)
]
